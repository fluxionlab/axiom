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
  owner : String
  now : @m.Points[Depot]?
  /// Of which depot that is.
  now_at : String?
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
fn Seen::is_cheap(self : Seen) -> Bool {
  self.in_ && self.price < 5L
}

///|
/// Whether nothing of it is another.
fn Seen::is_as(self : Seen, other : Seen) -> Bool {
  self.depot == other.depot &&
  self.now_at == other.now_at &&
  self.seen == other.seen &&
  self.qty == other.qty &&
  self.price == other.price &&
  self.rank == other.rank &&
  self.in_ == other.in_ &&
  self.site == other.site &&
  self.tag == other.tag
}

///|
let cap : @kernel.Cap = @kernel.Cap::mint()

///|
async fn all_seen(t : @trial.Trial) -> Array[Seen] {
  let f = parcel.f
  let depots = t.rows(depot).map(d => (d.id().pointer(), d.id().text(cap)))
  t
  .rows(parcel)
  .map(r => {
    id: r.id().text(cap),
    depot: r[f.depot].text(cap),
    owner: r[f.owner].text(cap),
    now: r[f.now],
    now_at: r[f.now].bind(at => {
      depots.iter().find_first(d => d.0 == at).map(d => d.1)
    }),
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
  let cheap = all.filter(p => p.is_cheap())
  [
    "every=\{all.length()}",
    "many=\{there.length()}",
    "worth=\{there.fold(init=0L, (sum, p) => sum + p.qty * p.price)}",
    "last=\{@debug.to_string(last.map(p => p.price))}",
    "first=\{@debug.to_string(first.map(p => p.price))}",
    "last_note=\{@debug.to_string(last.map(p => p.note))}",
    "first_note=\{@debug.to_string(first.map(p => p.note))}",
    "cheap=\{cheap.fold(init=0L, (sum, p) => sum + p.qty)}",
    "last_cheap=\{@debug.to_string(first_of(cheap, true).map(p => p.qty))}",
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
    "cheap=\{d[f.cheap]}",
    "last_cheap=\{@debug.to_string(d[f.last_cheap])}",
  ]
  for i, one in worked_out(mine) {
    if is_[i] != one {
      wrong.push("\{what}: is \{is_[i]}, comes to \{one}")
    }
  }
}

///|
/// How many of these groups have one that is in and not dear, and what their tags come to together.
fn of_spots(
  spots : Map[(String, Int64, Int64), Array[Seen]],
  which : ((String, Int64, Int64)) -> Bool,
) -> (Int32, Int64) {
  let mut many = 0
  let mut tags = 0L
  for key, mine in spots {
    if which(key) && mine.iter().any(p => p.is_cheap()) {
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
    let mut turned = 0
    for one in bays {
      if one[bay.f.site] == site && one[bay.f.next] == tag {
        before.push(one[bay.f.tag])
      }
      if one[bay.f.site] == tag && one[bay.f.tag] == site {
        turned += 1
      }
    }
    before.sort()
    let is_ = "\{b[bay.f.before]} \{@debug.to_string(b[bay.f.last_before])} \{b[bay.f.alike_]} \{b[bay.f.turned]}"
    let has_to = "\{before.length()} \{@debug.to_string(before.last())} 1 \{turned}"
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
    if mine.iter().any(p => p.is_cheap()) {
      let it = worked_out(mine)
      has_to.push(
        "\{key.0} \{key.1} \{key.2}: many=\{mine.filter(p => p.is_cheap()).length()} \{it[0]} \{it[2]} \{it[3]} \{it[6]}",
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
  let bays = t.rows(bay).map(b => b[bay.f.site])
  not_as(
    wrong,
    "yards",
    t
    .rows(yard)
    .map(r => {
      "\{r[y.site]}: every=\{r[y.there]} many=\{r[y.many]} last=\{@debug.to_string(r[y.last])} spots=\{r[y.spots]} bays=\{r[y.bays]}"
    }),
    yards
    .to_array()
    .map(one => {
      let it = worked_out(one.1)
      let spots = of_spots(spots, k => k.1 == one.0)
      "\{one.0}: \{it[0]} \{it[1]} \{it[3]} spots=\{spots.0} bays=\{bays.filter(site => site == one.0).length()}"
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
/// All that is there at one time.
priv struct Snap {
  all : Array[Seen]
  left : Map[String, Unit]
  bays : Map[(Int64, Int64), Unit]
}

///|
async fn snap(t : @trial.Trial) -> Snap {
  let left = Map([])
  for p in t.rows(person) {
    if p[person.f.presence] is Left {
      left[p.id().text(cap)] = ()
    }
  }
  let bays = Map([])
  for b in t.rows(bay) {
    bays[(b[bay.f.site], b[bay.f.tag])] = ()
  }
  { all: all_seen(t), left, bays, }
}

///|
/// The ways in which a parcel is counted: which group it is of, if of any, and whether it counts there.
let ways_counted : Array[(String, (Seen) -> String?, (Seen) -> Bool)] = [
  ("own", p => Some(p.depot), p => p.is_cheap()),
  ("now", p => p.now_at, p => p.is_cheap()),
  ("bay", p => p.tag.map(t => "\{p.site} \{t}"), p => p.is_cheap()),
  ("spot", p => p.tag.map(t => "\{p.depot} \{p.site} \{t}"), p => p.is_cheap()),
  ("yard", p => Some("\{p.site}"), _ => true),
]

///|
/// What has to come about, or the test says nothing of it: what a condition goes by is another and it counts as before;
/// what tells the group is not there, or no more, or only now; the last of a group goes, or the first comes, or both at
/// once; what is counted and what counts it are new together; and whoever is spoken of was erased before, is so in the
/// same dispatch, or only after.
fn Tally::note_what(self : Tally, was : Snap, now : Snap) -> Unit {
  let before = Map([])
  for p in was.all {
    before[p.id] = p
  }
  for way in ways_counted {
    let (name, group, counts) = way
    // A bay counts only where somebody has put it up.
    let there = (snap : Snap, p : Seen) => {
      name != "bay" || (p.tag is Some(t) && snap.bays.contains((p.site, t)))
    }
    let of = (snap : Snap) => {
      let out : Map[String, Array[String]] = Map([])
      for p in snap.all {
        if group(p) is Some(of) && counts(p) && there(snap, p) {
          out.get_or_init(of, () => []).push(p.id)
        }
      }
      out
    }
    for p in now.all {
      let is_new = !before.contains(p.id)
      let touched = match before.get(p.id) {
        None => true
        Some(b) => !b.is_as(p)
      }
      if group(p) is None {
        self.note("\{name}: of no group\{if is_new { ", new" } else { "" }}")
      }
      if before.get(p.id) is Some(b) {
        match (group(b), group(p)) {
          (Some(x), Some(y)) =>
            if x == y {
              if counts(b) && counts(p) && b.price != p.price {
                self.note("\{name}: goes by another, counts as before")
              }
            } else {
              self.note("\{name}: of another group")
            }
          (Some(_), None) => self.note("\{name}: of no group any more")
          (None, Some(_)) => self.note("\{name}: of a group only now")
          (None, None) => ()
        }
      }
      if counts(p) && group(p) is Some(_) && there(now, p) {
        if now.left.contains(p.owner) {
          if was.left.contains(p.owner) {
            if touched {
              self.note("\{name}: erased before")
            }
          } else {
            self.note(
              "\{name}: erased \{if touched { "at once" } else { "after" }}",
            )
          }
        }
        if name == "bay" && is_new && !there(was, p) {
          self.note("bay: both are new")
        }
      }
    }
    let first = of(was)
    let then = of(now)
    for g, ids in first {
      match then.get(g) {
        None => self.note("\{name}: the last goes")
        Some(others) =>
          if !ids.iter().any(id => others.contains(id)) {
            self.note("\{name}: the last goes and another comes")
          }
      }
    }
    for g, ids in then {
      if !first.contains(g) {
        self.note("\{name}: the first comes")
        if name is ("spot" | "yard") &&
          ids.iter().all(id => !before.contains(id)) {
          self.note("\{name}: both are new")
        }
        if name == "spot" &&
          was.all
          .iter()
          .any(p => group(p) == Some(g) && !counts(p) && !ids.contains(p.id)) {
          self.note("spot: the first comes where one is that does not count")
        }
      }
    }
  }
}

///|
/// All of that, but for what cannot be: a depot is there before all parcels, and whatever is at all belongs somewhere
/// and stands on some site.
fn has_to_come() -> Array[String] {
  let out = []
  for way in ways_counted {
    let name = way.0
    for
      what in [
        "goes by another, counts as before", "of another group", "of no group", "of no group, new",
        "of no group any more", "of a group only now", "the last goes", "the first comes",
        "the last goes and another comes", "both are new", "erased before", "erased at once",
        "erased after",
      ] {
      guard !(what.has_prefix("of ") &&
        (name == "own" || (name == "yard" && what != "of another group"))) &&
        !(what == "both are new" && name is ("own" | "now")) else {
        continue
      }
      out.push("\{name}: \{what}")
    }
  }
  out.push("spot: the first comes where one is that does not count")
  out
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
  // Some begin with bays that are there already, or few parcels would ever be of one.
  if seed % 3 != 0 {
    for site in 0L..<2L {
      for tag in 0L..<2L {
        ignore(
          t.seed(bay, [
            @trial.holds(bay.f.site, site),
            @trial.holds(bay.f.tag, tag),
            @trial.holds(bay.f.next, 1L - tag),
          ]),
        )
        hand.bays[(site, tag)] = ()
      }
    }
  }
  // Some have them all in one place, and the first ones do not count there: else hardly any would ever be the first that
  // counts where another is already.
  let few = seed % 4 == 3
  let sites = if few { 1 } else { 2 }
  let of_depots = if few { 1 } else { 3 }
  let wrong = []
  for turn in 0..<6 {
    let acts : Array[Array[Int64]] = []
    let at = []
    let of_whom = []
    for _ in 0..<(1 + dice.roll(8)) {
      let what = if made < 3L {
        Comes
      } else {
        // What brings a parcel from one group to another comes more often than the rest.
        match dice.roll(whats.length() + 6) {
          n if n < whats.length() => whats[n]
          n if n % 2 == 0 => Moves
          _ => Labels
        }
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
        (if few && turn == 0 { 5 + dice.roll(2) } else { dice.roll(7) }).to_int64(),
        makes,
        dice.roll(sites).to_int64(),
      ]
      let tag = dice.roll(3)
      if tag < 2 {
        one.push(tag.to_int64())
      }
      acts.push(one)
      at.push(dice.roll(of_depots))
      of_whom.push(who[dice.roll(3)])
    }
    let was = snap(t)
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
      tally.note_what(was, snap(t))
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
  let never = has_to_come().filter(what => !tally.0.contains(what))
  println("never came about: \{never.join("; ")}")
  if many >= 40 {
    assert_eq(never.length(), 0)
  }
  assert_eq(through, many)
  guard wrong is [] else {
    fail(
      "\{wrong.length()} wrong\n\{wrong[:if wrong.length() < 5 { wrong.length() } else { 5 }].to_owned().join("\n")}",
    )
  }
}
