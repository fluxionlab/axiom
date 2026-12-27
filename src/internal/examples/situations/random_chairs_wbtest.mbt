// Random rules over the chairs of a room, written in two ways: what has to hold is asked by the arm, or
// by the set. Both have to come to the same, and so has the list turned round, a request for an order
// included. Where every rule says where it stands, what comes of it is worked out by hand.

///|
struct Room {
  most : @m.Field[Room, Int64, @m.Mutable]
  sum : @m.Field[Room, Int64, @m.Derived]
}

///|
let room_pen : @m.Pen[Room] = @m.pen(@m.name("Room"), c => {
  most: c.mutable("most", @m.int),
  sum: c.derived("sum", @m.int),
})

///|
let room : @m.Entity[Room] = room_pen.entity()

///|
struct Chair {
  room : @m.Field[Chair, @m.Id[Room], @m.Link]
  k : @m.Field[Chair, Int64, @m.Fixed]
  n : @m.Field[Chair, Int64, @m.Mutable]
  st : @m.Field[Chair, St, @m.Staged]
}

///|
let chair_pen : @m.Pen[Chair] = @m.pen(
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
let chair : @m.Entity[Chair] = chair_pen.entity()

///|
struct Nudge {
  room : @m.Field[Nudge, @m.Id[Room], @m.Link]
  nth : @m.Field[Nudge, Int64, @m.Fixed]
  by : @m.Field[Nudge, Int64, @m.Fixed]
}

///|
let nudge_pen : @m.Pen[Nudge] = @m.pen(@m.name("Nudge"), c => {
  room: c.refers("room_id", room.name),
  nth: c.col("nth", @m.int),
  by: c.col("by", @m.int),
})

///|
let nudge : @m.Entity[Nudge] = nudge_pen.entity()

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
      nudge_pen.row(i.rows, [
        nudge.f.room.to(args[i.room]),
        nudge.f.nth.to(n.to_int64()),
        nudge.f.by.to(all[n]),
      ])
    })
  },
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
/// Where it stands among these. What they meet in is the chairs, and for those that write or read the limit of the room
/// the room as well, if one of these writes it.
fn[H] One::in_line(
  self : One,
  among : Array[One],
  e : @m.Event[H, Nudge],
  cases : @m.Cases[H, Nudge],
) -> @m.Cases[H, Nudge] {
  guard self.place is Some(place) else { cases }
  let by = [e[nudge.f.nth].first_least()]
  match self.rule {
    Limit(_) | LimitBy => room_pen.in_turn(place~, by~, cases)
    Through(BelowLimit, _, _) if among.any(one => {
        one.rule is (Limit(_) | LimitBy)
      }) => room_pen.in_turn(place~, by~, chair_pen.in_turn(place~, by~, cases))
    _ => chair_pen.in_turn(place~, by~, cases)
  }
}

///|
/// `among`: all the rules, this one too.
fn One::step(self : One, on_set : Bool, among : Array[One]) -> @m.Step[Nudge] {
  let f = chair.f
  match self.rule {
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
      let by = if which.falling { f.k.falling() } else { f.k.rising() }
      let rows = if which.old { @m.OnlyOld } else { @m.WithNew }
      @m.each(
        chair,
        within=f.room,
        of=e => e[nudge.f.room],
        if_none=if which.must { Some(no) } else { None },
        where_=(d, e) => if on_set { holds_raw(d, e) } else { @m.lit(true) },
        through=match which.take {
          Some(n) => @m.only_first(n, by~)
          None => chair_pen.rows_in_turn(by=[by])
        },
        rows~,
        (x, e) => {
          let then = chair_pen.apply(do_.effect(x, e))
          self.in_line(
            among,
            e,
            if on_set {
              @m.always(then)
            } else {
              @m.when(holds(x, e), then).otherwise(
                @m.skip(why="not one of them"),
              )
            },
          )
        },
      )
    }
    Limit(n) =>
      on_room((x, e) => {
        self.in_line(
          among,
          e,
          @m.always(room_pen.apply(x.set(room.f.most, @m.lit(n)))),
        )
      })
    LimitBy =>
      on_room((x, e) => {
        self.in_line(
          among,
          e,
          @m.always(room_pen.apply(x.set(room.f.most, e[nudge.f.by]))),
        )
      })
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
        (x, e) => {
          self.in_line(among, e, @m.always(chair_pen.apply(do_.effect(x, e))))
        },
      )
    Make(k, do_) =>
      @m.at(
        chair,
        e => {
          chair_pen.or_born(
            [f.room.matches(e[nudge.f.room]), f.k.matches(k_of(k, e))],
            [f.n.from(@m.lit(0L)), f.st.born(P)],
          )
        },
        (x, e) => {
          self.in_line(among, e, @m.always(chair_pen.apply(do_.effect(x, e))))
        },
      )
    NewChair(i) =>
      on_room((x, e) => {
        self.in_line(
          among,
          e,
          @m.always(
            chair_pen.births(_ => {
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
/// Whether the number in the payload has a say in it, or the place it has there.
fn One::by_event(self : One) -> Bool {
  match self.rule {
    LimitBy | NewChair(_) => true
    Limit(_) => false
    AtKey(k, do_, _) | Make(k, do_) => k == 0L || do_ is AddBy
    Through(if_, do_, _) => if_ is BelowBy || do_ is AddBy
  }
}

///|
/// The chairs by hand: the number, n and the state; and those that are made here.
priv struct Chairs_ {
  rows : Array[(Int64, Int64, String)]
  made : Array[Int64]
  /// Which turn has made the row with this number as one of its own.
  by : Map[Int64, Int32]
  limit : Int64
}

///|
/// One turn after the other: which of the rules, and for which of the numbers in the payload. `None`: refused.
fn chairs_after(
  ones : Array[One],
  by : Array[Int64],
  chairs : Array[(Int64, Int64)],
  limit : Int64,
  turns : Array[(Int32, Int32)],
) -> Chairs_? {
  let mut limit = limit
  let rows : Array[(Int64, Int64, String)] = chairs.map(s => (s.0, s.1, "p"))
  // To make a row and to take it away again in one dispatch is not let through.
  let made : Array[Int64] = []
  let by_whom : Map[Int64, Int32] = Map([])
  let sweep = () => {
    let bad = rows.any(row => row.2 == "gone" && made.contains(row.0))
    rows.retain(row => row.2 != "gone")
    bad
  }
  for turn in turns {
    let (i, nth) = turn
    let n = by[nth]
    match ones[i].rule {
      Limit(x) => limit = x
      LimitBy => limit = n
      NewChair(i) => {
        made.push(nth.to_int64() + 6L + i * 10L)
        by_whom[nth.to_int64() + 6L + i * 10L] = turn.0 * 100 + nth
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
          return None
        }
        if sweep() {
          return None
        }
      }
      AtKey(k, do_, must) => {
        let k = if k == 0L { nth.to_int64() + 6L } else { k }
        match rows.search_by(row => row.0 == k) {
          Some(at) => rows[at] = do_.by_hand(rows[at], n)
          None => if must { return None }
        }
        if sweep() {
          return None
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
          return None
        }
      }
    }
  }
  Some({ rows, made, by: by_whom, limit, })
}

///|
fn Chairs_::t(self : Chairs_) -> String {
  let { rows, limit, .. } = self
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
/// Every order that is not said against, and what comes of each; and what comes of it where nobody sees
/// what the others do of whom nothing is said (`put_together`).
fn chairs_every_way(
  ones : Array[One],
  by : Array[Int64],
  chairs : Array[(Int64, Int64)],
  limit : Int64,
) -> (Array[String], Array[String], Array[String]) {
  let turns = []
  for i in 0..<ones.length() {
    for nth in 0..<by.length() {
      turns.push((i, nth))
    }
  }
  let before = (a : Int32, b : Int32) => {
    ones[turns[a].0].place is Some(p) &&
    ones[turns[b].0].place is Some(q) &&
    (p < q || (p == q && turns[a].1 < turns[b].1))
  }
  let after = (line : Array[Int32]) => {
    chairs_after(ones, by, chairs, limit, line.map(i => turns[i]))
  }
  let hand = every_order(turns.length(), before, line => {
    match after(line) {
      Some(all) => all.t()
      None => "refused"
    }
  })
  // The same done for two causes that have no say in it: that is no question of who is first, and the
  // second finds what the first has done.
  let in_turn = (a : Int32, b : Int32) => {
    before(a, b) ||
    (
      turns[a].0 == turns[b].0 &&
      turns[a].1 < turns[b].1 &&
      !ones[turns[a].0].by_event()
    )
  }
  let rows = (line : Array[Int32]) => {
    after(line).map(all => {
      let cells : Map[String, Cell_] = Map([])
      let born : Map[String, Cell_] = Map([])
      for r in all.rows {
        cells["\{r.0} n"] = N(r.1)
        cells["\{r.0} st"] = T(r.2)
        cells["\{r.0} by"] = T("\{all.by.get(r.0).unwrap_or(-1)}")
        if all.made.contains(r.0) {
          born["\{r.0} n"] = N(0L)
          born["\{r.0} st"] = T("p")
        }
      }
      cells["limit"] = N(all.limit)
      let keys : Map[String, String] = Map([])
      for r in all.rows {
        keys["\{r.0}"] = "\{r.0}"
      }
      let sum = all.rows.fold(init=0L, (s, r) => s + r.1)
      { cells, born, keys, totals: { "sum": sum }, }
    })
  }
  let asks = has_to_ask(
    turns.length(),
    before,
    (i, _) => {
      let (rule, nth) = turns[i]
      let one = ones[rule]
      {
        rule,
        alike: !one.by_event(),
        set: if one.rule is Through(_, _, { old: false, .. }) {
          Some("all")
        } else {
          None
        },
        takes: match one.rule {
          Make(0L, _) => Some(("\{nth.to_int64() + 6L}", true))
          Make(k, _) => Some(("\{k}", true))
          _ => None
        },
        reads: if one.rule is Through(SumBelow(_), _, _) {
          ["sum"]
        } else {
          []
        },
      }
    },
    rows,
  )
  let all = put_together(turns.length(), in_turn, rows)
  let together = match all {
    None => ["refused"]
    Some(all) =>
      all.map(cells => {
        let rows = []
        for name, cell in cells {
          if name.strip_suffix(" st") is Some(k) &&
            cell is T(st) &&
            cells.get("\{k} n") is Some(N(n)) {
            rows.push(
              (@string.parse_int64(k) catch { _ => abort("no number") }, n, st),
            )
          }
        }
        let limit = if cells.get("limit") is Some(N(n)) { n } else { 0L }
        Chairs_::{ rows, made: [], by: Map([]), limit, }.t()
      })
  }
  (hand, together, asks)
}

///|
async fn done_by(
  store : @app.Store,
  ones : Array[One],
  on_set : Bool,
  by : Array[Int64],
  chairs : Array[(Int64, Int64)],
  limit : Int64,
  tries? : Tries,
) -> (String, Bool) {
  let m = @m.module_(
    "chairs",
    [room.part(), nudge.part(), chair.part(), nudge_all.part()],
    wires=w => {
      w.compute(
        room.f.sum,
        @m.sum(chair, by=chair.f.room, value=x => x[chair.f.n], where_=_ => {
          @m.lit(true)
        }),
      )
      w.on(nudge.born(), ones.map(one => one.step(on_set, ones)))
    },
  )
  let trial = opened([m], store)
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
    trial,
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
  let old = trial.layer_notes().any(n => n.contains("goes by what was"))
  let late = held_late(trial, tries?)
  trial.close()
  let got = if got == "made and removed" { "refused" } else { got }
  ("\{got}\{late}", old)
}

///|
async test "asked by the arm and asked by the set are one business" {
  let tries = Tries::new("chairs")
  for seed in tries.seeds() {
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
      tries.on(store => done_by(store, ones, on_set, by, chairs, limit, tries~))
    }
    let arm = run(false).0
    let got = run(true)
    let set = got.0
    ones.rev_in_place()
    let turned = run(true).0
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
    let (hand, together, asks) = chairs_every_way(ones, by, chairs, limit)
    ignore(tries.compare(got, hand, said=all_said, together~, asks~, show))
  }
  tries.ends([
    "all said: done", "all said: refused", "free: done", "free: needs an order",
  ])
}
