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
  qty : Int64
  price : Int64
  rank : Int64
  note : String
  in_ : Bool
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
    qty: r[f.qty],
    price: r[f.price],
    rank: r[f.rank],
    note: match r[f.note] {
      Known(text) => text
      Erased => ""
    },
    in_: r[f.phase] is In,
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
/// What is not what comes of working it out again.
async fn not_the_same(t : @trial.Trial) -> Array[String] {
  let all = all_seen(t)
  let wrong = []
  let f = depot.f
  for d in t.rows(depot) {
    let id = d.id().text(cap)
    let is_ = [
      "every=\{d[f.every]}",
      "many=\{d[f.many]}",
      "worth=\{d[f.worth]}",
      "last=\{@debug.to_string(d[f.last])}",
      "first=\{@debug.to_string(d[f.first])}",
      "last_note=\{@debug.to_string(d[f.last_note])}",
      "first_note=\{@debug.to_string(d[f.first_note])}",
    ]
    for i, one in worked_out(all.filter(p => p.depot == id)) {
      if is_[i] != one {
        wrong.push("depot \{d[f.no]}: is \{is_[i]}, comes to \{one}")
      }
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
  for no in 0..<3 {
    ignore(t.seed(depot, [@trial.holds(depot.f.no, no.to_int64())]))
  }
  let mut made = 0L
  let wrong = []
  for turn in 0..<6 {
    let acts : Array[Array[Int64]] = []
    let of_whom = []
    for _ in 0..<(1 + dice.roll(8)) {
      let what = if made < 3L { 6 } else { dice.roll(whats.length()) }
      // Whoever has left does not come back, so few do.
      let what = if what == 8 && dice.roll(3) != 0 { 6 } else { what }
      let parcel = dice.roll(made.to_int() + 1).to_int64()
      let makes = if what is (6 | 7) {
        made += 1L
        made - 1L
      } else {
        -1L
      }
      acts.push([
        what.to_int64(),
        parcel,
        dice.roll(3).to_int64(),
        dice.roll(7).to_int64(),
        makes,
      ])
      of_whom.push(who[dice.roll(3)])
    }
    let end = try {
      ignore(
        t
        .app()
        .dispatch(doing, by=system, [
          doing.f.acts.to(acts),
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
    if !(end is ("done" | "made and removed")) {
      wrong.push(
        "seed \{seed} turn \{turn}: \{end}\n  \{@debug.to_string(acts)}",
      )
    }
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
