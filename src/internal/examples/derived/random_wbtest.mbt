// Acts made up at random, many in one dispatch. After each dispatch everything that is computed is what comes of
// working it out again from all the rows that are there.
//
// AXIOM_RANDOM_FIRST and AXIOM_RANDOM_MANY: the seed to begin with and how many. AXIOM_RANDOM_ON=pg: on PostgreSQL.

///|
let start : @m.Time = @m.at_ms(1_750_000_000_000L)

///|
fn told_of(error : Error) -> String {
  match error {
    @app.Rejected(found) => found.map(f => "\{f}").join("\n")
    @app.Broken(why) => "broken: \{why}"
    @m.Refused(code~, ..) => code
    error => "\{error}"
  }
}

///|
priv struct Dice(Ref[UInt64])

///|
fn Dice::new(seed : Int32) -> Dice {
  let dice = Dice(Ref(seed.to_int64().reinterpret_as_uint64() * 7919UL + 1UL))
  for _ in 0..<5 {
    ignore(dice.roll(2))
  }
  dice
}

///|
/// A number from 0 to `n`, without `n`.
fn Dice::roll(self : Dice, n : Int32) -> Int32 {
  self.0.val = self.0.val * 6364136223846793005UL + 1442695040888963407UL
  ((self.0.val >> 33) % n.to_int64().reinterpret_as_uint64())
  .reinterpret_as_int64()
  .to_int()
}

///|
/// A parcel as it is there.
priv struct Seen {
  id : String
  depot : String
  now : @m.Points[Depot]?
  seen : Int64?
  no : Int64
  qty : Int64
  price : Int64
  rank : Int64
  note : String
  in_ : Bool
  site : Int64
  tag : Int64?
}

///|
let cap : @kernel.Cap = @kernel.Cap::mint()

///|
async fn all_seen(t : @trial.Trial) -> Array[Seen] {
  let f = parcel.f
  t
  .rows(parcel)
  .map(r => {
    id: r.id().text(cap),
    depot: r[f.depot].text(cap),
    now: r[f.now],
    seen: r[f.seen],
    no: r[f.no],
    qty: r[f.qty],
    price: r[f.price],
    rank: r[f.rank],
    note: match r[f.note] {
      Known(text) => text
      Erased => ""
    },
    in_: r[f.phase] is In,
    site: r[f.site],
    tag: r[f.tag],
  })
}

///|
/// The one that comes first of these, or last: by rank, and by id where that is the same.
fn first_of(all : Array[Seen], last : Bool) -> Seen? {
  let mut best : Seen? = None
  for one in all {
    let before = match best {
      None => true
      Some(b) => {
        let c = one.rank.compare(b.rank)
        let c = if c == 0 { one.id.compare(b.id) } else { c }
        if last {
          c > 0
        } else {
          c < 0
        }
      }
    }
    if before {
      best = Some(one)
    }
  }
  best
}

///|
/// What is computed of these, one text for each column.
fn worked_out(all : Array[Seen]) -> Array[String] {
  let there = all.filter(p => p.in_)
  let last = first_of(there, true)
  let first = first_of(there, false)
  [
    "every=\{all.length()}",
    "many=\{there.length()}",
    "worth=\{there.fold(init=0L, (sum, p) => sum + p.qty * p.price)}",
    "last=\{@debug.to_string(last.map(p => p.price))}",
    "first=\{@debug.to_string(first.map(p => p.price))}",
    "last_note=\{@debug.to_string(last.map(p => p.note))}",
    "first_note=\{@debug.to_string(first.map(p => p.note))}",
  ]
}

///|
fn[E] same(
  wrong : Array[String],
  d : @m.Row[E],
  what : String,
  f : Counted[E],
  mine : Array[Seen],
) -> Unit raise {
  let is_ = [
    "every=\{d[f.every]}",
    "many=\{d[f.many]}",
    "worth=\{d[f.worth]}",
    "last=\{@debug.to_string(d[f.last])}",
    "first=\{@debug.to_string(d[f.first])}",
    "last_note=\{@debug.to_string(d[f.last_note])}",
    "first_note=\{@debug.to_string(d[f.first_note])}",
  ]
  for i, one in worked_out(mine) {
    if is_[i] != one {
      wrong.push("\{what}: is \{is_[i]}, comes to \{one}")
    }
  }
}

///|
/// How many of these groups have one that is in, and what their tags come to together.
fn of_spots(
  spots : Map[(String, Int64, Int64), Array[Seen]],
  which : ((String, Int64, Int64)) -> Bool,
) -> (Int32, Int64) {
  let mut many = 0
  let mut tags = 0L
  for key, mine in spots {
    if which(key) && mine.iter().any(p => p.in_) {
      many += 1
      tags += key.2
    }
  }
  (many, tags)
}

///|
/// Told where these are not the same, in whatever order.
fn not_as(
  wrong : Array[String],
  what : String,
  is_ : Array[String],
  has_to : Array[String],
) -> Unit {
  is_.sort()
  has_to.sort()
  if is_ != has_to {
    wrong.push(
      "\{what}: is\n    \{is_.join("\n    ")}\n  comes to\n    \{has_to.join("\n    ")}",
    )
  }
}

///|
/// What is not what comes of working it out again.
async fn not_the_same(t : @trial.Trial) -> Array[String] {
  let all = all_seen(t)
  let wrong = []
  let depots : Array[(@m.Points[Depot], Int64)] = []
  for d in t.rows(depot) {
    let id = d.id().text(cap)
    let at = d.id().pointer()
    depots.push((at, d[depot.f.level]))
    same(
      wrong,
      d,
      "depot \{d[depot.f.no]}, its own",
      depot.f.own,
      all.filter(p => p.depot == id),
    )
    same(
      wrong,
      d,
      "depot \{d[depot.f.no]}, here now",
      depot.f.at_now,
      all.filter(p => p.now == Some(at)),
    )
  }
  let bays = t.rows(bay)
  for b in bays {
    let (site, tag) = (b[bay.f.site], b[bay.f.tag])
    let before = []
    for one in bays {
      if one[bay.f.site] == site && one[bay.f.next] == tag {
        before.push(one[bay.f.tag])
      }
    }
    before.sort()
    let is_ = "\{b[bay.f.before]} \{@debug.to_string(b[bay.f.last_before])}"
    let has_to = "\{before.length()} \{@debug.to_string(before.last())}"
    if is_ != has_to {
      wrong.push("bay \{site} \{tag}, before it: is \{is_}, comes to \{has_to}")
    }
    same(
      wrong,
      b,
      "bay \{site} \{tag}",
      bay.f.its,
      all.filter(p => p.site == site && p.tag == Some(tag)),
    )
  }
  // One for each group there is, and none beside.
  let spots : Map[(String, Int64, Int64), Array[Seen]] = Map([])
  let yards : Map[Int64, Array[Seen]] = Map([])
  for p in all {
    yards.get_or_init(p.site, () => []).push(p)
    if p.tag is Some(tag) {
      spots.get_or_init((p.depot, p.site, tag), () => []).push(p)
    }
  }
  let has_to = []
  for key, mine in spots {
    if mine.iter().any(p => p.in_) {
      let it = worked_out(mine)
      has_to.push(
        "\{key.0} \{key.1} \{key.2}: \{it[1]} \{it[0]} \{it[2]} \{it[3]} \{it[6]}",
      )
    }
  }
  let s = spot.f
  let is_ = t
    .rows(spot)
    .map(r => {
      "\{r[s.depot].text(cap)} \{r[s.site]} \{r[s.tag]}: many=\{r[s.there]} every=\{r[s.every]} worth=\{r[s.worth]} last=\{@debug.to_string(r[s.last])} first_note=\{@debug.to_string(r[s.first_note])}"
    })
  not_as(wrong, "spots", is_, has_to)
  let y = yard.f
  not_as(
    wrong,
    "yards",
    t
    .rows(yard)
    .map(r => {
      "\{r[y.site]}: every=\{r[y.there]} many=\{r[y.many]} last=\{@debug.to_string(r[y.last])} spots=\{r[y.spots]}"
    }),
    yards
    .to_array()
    .map(one => {
      let it = worked_out(one.1)
      let spots = of_spots(spots, k => k.1 == one.0)
      "\{one.0}: \{it[0]} \{it[1]} \{it[3]} spots=\{spots.0}"
    }),
  )
  not_as(
    wrong,
    "spots of depots",
    t
    .rows(depot)
    .map(d => "\{d.id().text(cap)}: \{d[depot.f.spots]} \{d[depot.f.tags]}"),
    t
    .rows(depot)
    .map(d => {
      let id = d.id().text(cap)
      let (many, tags) = of_spots(spots, k => k.0 == id)
      "\{id}: \{many} \{tags}"
    }),
  )
  let page = t
    .app()
    .ask(levels, by=t.door().visitor(until=start.plus(@m.days(1)), claims=[]), [])
  assert_eq(page.rows.length(), all.length())
  for got in page.rows {
    let p = all.iter().find_first(p => p.no == got[levels.f.no]).unwrap()
    let there = p.now.bind(at => {
      depots.iter().find_first(l => l.0 == at).map(l => l.1)
    })
    if got[levels.f.level] != there {
      wrong.push(
        "parcel \{p.no}: its level is \{@debug.to_string(got[levels.f.level])}, that of its depot \{@debug.to_string(there)}",
      )
    }
  }
  wrong
}

///|
fn number(name : String, otherwise : Int32) -> Int32 raise {
  match @env.get_env_var(name) {
    Some(text) => @string.parse_int(text)
    None => otherwise
  }
}

///|
/// What was gone through, and how often each thing came about.
priv struct Tally(Map[String, Int32])

///|
fn Tally::note(self : Tally, what : String) -> Unit {
  self.0[what] = self.0.get(what).unwrap_or(0) + 1
}

///|
/// Where each parcel is and what level it has seen, and the level of each depot, gone through by hand.
priv struct ByHand {
  parcels : Map[Int64, (Int32?, Int64?)]
  levels : Array[Int64]
  bays : Map[(Int64, Int64), Unit]
}

///|
/// The acts one after the other: first what the parcels do, and then what the depots do.
fn ByHand::does(
  self : ByHand,
  acts : Array[Array[Int64]],
  at : Array[Int32],
) -> Unit {
  for i, one in acts {
    let (no, makes) = (one[1], one[3])
    guard self.parcels.get(no) is Some((now, seen)) else { continue }
    match whats[one[0].to_int()] {
      Moves => self.parcels[no] = (Some(at[i]), seen)
      Away => self.parcels[no] = (None, seen)
      Looks => self.parcels[no] = (now, now.map(d => self.levels[d]))
      Goes => self.parcels.remove(no)
      Doubles => self.parcels[makes] = (None, None)
      _ => ()
    }
  }
  for i, one in acts {
    match whats[one[0].to_int()] {
      Comes => self.parcels[one[3]] = (None, None)
      Lifts => self.levels[at[i]] = one[2]
      _ => ()
    }
  }
}

///|
/// Whether no two bays end up with one label. All that are taken down are before any is put up.
fn ByHand::bays_after(
  self : ByHand,
  acts : Array[Array[Int64]],
) -> Map[(Int64, Int64), Unit]? {
  let bays = self.bays.copy()
  let label = (one : Array[Int64]) => (one[4], one.get(5).unwrap_or(0L))
  for one in acts {
    if whats[one[0].to_int()] is Shuts {
      bays.remove(label(one))
    }
  }
  for one in acts {
    if whats[one[0].to_int()] is Opens {
      if bays.contains(label(one)) {
        return None
      }
      bays[label(one)] = ()
    }
  }
  Some(bays)
}

///|
async fn goes_through(
  modules : Array[@m.Module],
  store : @app.Store,
  seed : Int32,
  tally : Tally,
) -> Array[String] {
  let dice = Dice::new(seed)
  let t = @trial.Trial::open(modules, store~, starts_at=start)
  let system = t.door().system("whoever is at the door")
  let people = Array::make(3, 0).mapi((i, _) => i.to_int64())
  let who = []
  for no in people {
    who.push(
      t.seed(person, [
        @trial.holds(person.f.no, no),
        @trial.holds(person.f.presence, Here),
      ]),
    )
  }
  let depots = []
  for no in 0..<3 {
    depots.push(
      t.seed(depot, [
        @trial.holds(depot.f.no, no.to_int64()),
        @trial.holds(depot.f.level, 0L),
      ]),
    )
  }
  let mut made = 0L
  let hand : ByHand = { parcels: Map([]), levels: [0L, 0L, 0L], bays: Map([]), }
  let wrong = []
  for turn in 0..<6 {
    let acts : Array[Array[Int64]] = []
    let at = []
    let of_whom = []
    for _ in 0..<(1 + dice.roll(8)) {
      let what = if made < 3L {
        Comes
      } else {
        whats[dice.roll(whats.length())]
      }
      // Whoever has left does not come back, so few do.
      let what = if what is Leaves && dice.roll(3) != 0 { Comes } else { what }
      let parcel = dice.roll(made.to_int() + 1).to_int64()
      let makes = if what is (Comes | Doubles) {
        made += 1L
        made - 1L
      } else {
        -1L
      }
      let one = [
        whats.search(what).unwrap().to_int64(),
        parcel,
        dice.roll(7).to_int64(),
        makes,
        dice.roll(2).to_int64(),
      ]
      let tag = dice.roll(3)
      if tag < 2 {
        one.push(tag.to_int64())
      }
      acts.push(one)
      at.push(dice.roll(3))
      of_whom.push(who[dice.roll(3)])
    }
    let end = try {
      ignore(
        t
        .app()
        .dispatch(doing, by=system, [
          doing.f.acts.to(acts),
          doing.f.depots.to(at.map(d => depots[d])),
          doing.f.who.to(of_whom),
        ]),
      )
      "done"
    } catch {
      error => told_of(error)
    }
    // One that is made and goes in the same dispatch is refused whole, and nothing of it is there afterwards.
    let end = if end.contains("made by this very dispatch and is removed") {
      "made and removed"
    } else {
      end
    }
    tally.note(end)
    let bays = hand.bays_after(acts)
    if (
        !(end is ("done" | "made and removed")) &&
        !(end == "taken" && bays is None)
      ) ||
      (end == "done" && bays is None) {
      wrong.push(
        "seed \{seed} turn \{turn}: \{end}\n  \{@debug.to_string(acts)}",
      )
    }
    if end == "done" {
      hand.does(acts, at)
      hand.bays.clear()
      bays.unwrap_or(Map([])).each((label, _) => hand.bays[label] = ())
    }
    let is_ = t
      .rows(parcel)
      .map(p => {
        (
          p[parcel.f.no],
          depots.search_by(d => p[parcel.f.now] == Some(d.pointer())),
          p[parcel.f.seen],
        )
      })
    is_.sort_by_key(p => p.0)
    let has_to = hand.parcels.to_array().map(p => (p.0, p.1.0, p.1.1))
    has_to.sort_by_key(p => p.0)
    if @debug.to_string(is_) != @debug.to_string(has_to) {
      wrong.push(
        "seed \{seed} turn \{turn}: where they are and what they have seen is \{@debug.to_string(is_)}, by hand \{@debug.to_string(has_to)}\n  \{@debug.to_string(acts)} \{@debug.to_string(at)}",
      )
    }
    assert_eq(t.rows(bay).length(), hand.bays.length())
    for one in not_the_same(t) {
      wrong.push(
        "seed \{seed} turn \{turn}: \{one}\n  \{@debug.to_string(acts)}",
      )
    }
    if !(wrong is []) {
      break
    }
  }
  let ends = t.loose_ends()
  if !ends.none() {
    wrong.push(
      "seed \{seed}: loose ends \{(ends.payload + ends.unlocked).join(", ")}",
    )
  }
  t.close()
  wrong
}

///|
async test "whatever is done in one dispatch, what is computed is what comes of working it out again" {
  let first = number("AXIOM_RANDOM_FIRST", 1)
  let many = number("AXIOM_RANDOM_MANY", 40)
  let on_pg = @env.get_env_var("AXIOM_RANDOM_ON") is Some("pg")
  let tally = Tally(Map([]))
  let wrong = []
  let mut through = 0
  let one = async fn(store : @app.Store, seed : Int32) {
    wrong.append(goes_through([depots], store, seed, tally)) catch {
      error => {
        tally.note("stopped")
        wrong.push("seed \{seed} stopped: \{told_of(error)}")
      }
    }
  }
  for seed in first..<(first + many) {
    if on_pg {
      @bench.on_postgres("derived_random", async fn(url) {
        one(@app.postgres(url), seed)
      })
    } else {
      one(@app.sqlite(":memory:"), seed)
    }
    through += 1
  }
  println("gone through, \{through} in all: \{@debug.to_string(tally.0)}")
  assert_eq(through, many)
  guard wrong is [] else {
    fail(
      "\{wrong.length()} wrong\n\{wrong[:if wrong.length() < 5 { wrong.length() } else { 5 }].to_owned().join("\n")}",
    )
  }
}
