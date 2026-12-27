// Random rules that take the row with a number, or make it where there is none, in both ways of saying so;
// among others by which a number is given up, or comes to be another row's.

///|
struct Bay {
  x : @m.Field[Bay, Int64, @m.Fixed]
}

///|
let bay_pen : @m.Pen[Bay] = @m.pen(@m.name("Bay"), c => {
  x: c.col("x", @m.int),
})

///|
let bay : @m.Entity[Bay] = bay_pen.entity()

///|
struct Boat {
  bay : @m.Field[Boat, @m.Id[Bay]?, @m.Link]
  k : @m.Field[Boat, Int64, @m.Mutable]
  n : @m.Field[Boat, Int64, @m.Mutable]
  st : @m.Field[Boat, St, @m.Staged]
}

///|
/// `held`: no other boat has its number while it is free or held; otherwise, none ever.
fn boats_with(held : Bool) -> @m.Pen[Boat] {
  @m.pen(
    @m.name("Boat"),
    c => {
      bay: c.refers_opt("bay_id", bay.name, on_remove=@m.RemoveToo),
      k: c.mutable("k", @m.int),
      n: c.mutable("n", @m.int),
      st: c.state("st", all=all_st, born=[P, D]),
    },
    keys=c => {
      [
        if held {
          @m.key([c.k.col()], while_=c.st.in_([P, H]), or_refuse=no)
        } else {
          @m.key([c.k.col()], or_refuse=no)
        },
      ]
    },
  )
}

///|
/// What is made along with a boat.
struct Pass {
  n : @m.Field[Pass, Int64, @m.Fixed]
}

///|
let pass_pen : @m.Pen[Pass] = @m.pen(@m.name("Pass"), c => {
  n: c.col("n", @m.int),
})

///|
let pass : @m.Entity[Pass] = pass_pen.entity()

///|
struct Moor {
  a : @m.Field[Moor, @m.Id[Boat], @m.Told]
  b : @m.Field[Moor, @m.Id[Boat], @m.Told]
  bay_a : @m.Field[Moor, @m.Id[Bay], @m.Told]
  bay_b : @m.Field[Moor, @m.Id[Bay], @m.Told]
  quay : @m.Field[Moor, @m.Id[Bay], @m.Told]
  one : @m.Field[Moor, Int64, @m.Told]
}

///|
let moor : @m.Interaction[Moor, Unit, @m.System] = @m.interaction(
  "Moor",
  who=@m.system,
  outcome=@m.done(),
  i => {
    a: i.arg_id(
      "a_id",
      @m.name("Boat"),
      @m.anyones().on_its_own(why="any of them"),
    ),
    b: i.arg_id(
      "b_id",
      @m.name("Boat"),
      @m.anyones().on_its_own(why="any of them"),
    ),
    bay_a: i.arg_id(
      "bay_a_id",
      bay.name,
      @m.anyones().on_its_own(why="any of them"),
    ),
    bay_b: i.arg_id(
      "bay_b_id",
      bay.name,
      @m.anyones().on_its_own(why="any of them"),
    ),
    quay: i.arg_id(
      "quay_id",
      bay.name,
      @m.anyones().on_its_own(why="any of them"),
    ),
    one: i.arg("one", @m.int),
  },
)

///|
/// What is done to a boat that is found.
#derive(Eq)
priv enum With {
  Nothing
  Adds(Int64)
  /// One more, but by a number of the payload.
  AddsTold
  Twice
  PutTo(Int64)
  Holds
  Ends
  CastOff
  Comes(Int64) // to have this number
}

///|
/// How the boat is born that is made where there is none.
priv struct AsNew {
  k : Int64
  n : Int64
  /// Its number is taken from the payload.
  told : Bool
  done : Bool
  pass : Bool
}

///|
priv enum Berth {
  /// One of the boats by its id.
  To(Int32, With)
  /// A bay goes, and what is in it goes along.
  Fills(Int32)
  /// `or_born`
  Sure(Int64, With, Int64)
  /// By the key, and born where it is missing.
  Looks(Int64, With, AsNew)
  New(Int64)
}

///|
priv struct OnBoats {
  berth : Berth
  place : Int32?
}

///|
fn With::t(self : With) -> String {
  match self {
    Nothing => "nothing"
    Adds(x) => "n+\{x}"
    AddsTold => "n+told"
    Twice => "n*2"
    PutTo(x) => "n:=\{x}"
    Holds => "hold"
    Ends => "ends"
    CastOff => "removed"
    Comes(k) => "k:=\{k}"
  }
}

///|
fn OnBoats::t(self : OnBoats) -> String {
  (match self.berth {
    To(i, w) => "boat \{i}: \{w.t()}"
    Fills(i) => "bay \{i} goes"
    Sure(k, w, n) => "sure of k=\{k} (n=\{n}): \{w.t()}"
    Looks(k, w, new) =>
      "k=\{k} or new k=\{new.k}\{if new.told { " told" } else { "" }} n=\{new.n}\{if new.done { " done" } else { "" }}\{if new.pass { " and a pass" } else { "" }}: \{w.t()}"
    New(k) => "new k=\{k}"
  }) +
  (if self.place is Some(p) { " @\{p}" } else { "" })
}

///|
/// It looks for a number, and the boat it makes does not have it.
fn Berth::makes_another(self : Berth, held : Bool) -> Bool {
  self is Looks(k, _, new) && (new.k != k || (held && new.done))
}

///|
fn OnBoats::step(
  self : OnBoats,
  d_pen : @m.Pen[Boat],
  i : Moor,
  held : Bool,
) -> @m.Step[Moor] {
  let d = d_pen.entity()
  let f = d.f
  let does = (x : @m.Host[Boat, Moor], e : @m.Event[Boat, Moor], with_ : With) => {
    match with_ {
      Nothing => @m.always(@m.skip(why="nothing"))
      Adds(v) => @m.always(d_pen.apply(x.set(f.n, x[f.n] + @m.lit(v))))
      AddsTold => @m.always(d_pen.apply(x.set(f.n, x[f.n] + e[i.one])))
      Twice => @m.always(d_pen.apply(x.set(f.n, x[f.n] + x[f.n])))
      PutTo(v) => @m.always(d_pen.apply(x.set(f.n, @m.lit(v))))
      Holds =>
        @m.when(
          x[f.st].among([P]),
          d_pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no)),
        ).otherwise(@m.skip(why="not free"))
      Ends =>
        @m.when(
          x[f.st].among([P, H]),
          d_pen.apply(x.moves(f.st, from=[P, H], to=D, or_refuse=no)),
        ).otherwise(@m.skip(why="done"))
      CastOff => @m.always(d_pen.apply(x.remove()))
      Comes(k) => @m.always(d_pen.apply(x.set(f.k, @m.lit(k))))
    }
  }
  match self.berth {
    To(n, with_) =>
      @m.at(
        d,
        e => {
          @m.by_id(
            e[if n == 0 { i.a } else { i.b }],
            missing=@m.skip(why="gone"),
          )
        },
        (x, e) => in_its_turn(d_pen, self.place, does(x, e, with_)),
      )
    Fills(n) =>
      @m.at(
        bay,
        e => {
          @m.by_id(
            e[if n == 0 { i.bay_a } else { i.bay_b }],
            missing=@m.skip(why="gone"),
          )
        },
        (x, _) => {
          in_its_turn(d_pen, self.place, @m.always(bay_pen.apply(x.remove())))
        },
      )
    Sure(k, with_, n) =>
      @m.at(
        d,
        _ => {
          d_pen.or_born([f.k.matches(@m.lit(k))], [
            f.n.from(@m.lit(n)),
            f.st.born(P),
            f.bay.from(@m.none()),
          ])
        },
        (x, e) => in_its_turn(d_pen, self.place, does(x, e, with_)),
      )
    Looks(k, with_, new) =>
      @m.at(
        d,
        e => {
          let made = d_pen.born(_ => {
            [
              if new.told {
                f.k.from(e[i.one] + @m.lit(new.k - 1L))
              } else {
                f.k.from(@m.lit(new.k))
              },
              f.n.from(@m.lit(new.n)),
              f.st.born(if new.done { D } else { P }),
              f.bay.from(@m.none()),
            ]
          })
          let missing = if new.pass {
            d_pen.apply(made, more=[
              pass_pen.born(_ => [pass.f.n.from(@m.lit(new.n))]),
            ])
          } else {
            d_pen.apply(made)
          }
          let key = [f.k.matches(@m.lit(k))]
          if held {
            @m.by_key_while(key, f.st.in_([P, H]), missing~)
          } else {
            @m.by_key(key, missing~)
          }
        },
        (x, e) => in_its_turn(d_pen, self.place, does(x, e, with_)),
      )
    New(k) =>
      @m.at(bay, e => @m.by_id(e[i.quay]), (_, _) => {
        in_its_turn(
          d_pen,
          self.place,
          @m.always(
            d_pen.births(_ => {
              [
                f.k.from(@m.lit(k)),
                f.n.from(@m.lit(9L)),
                f.st.born(P),
                f.bay.from(@m.none()),
              ]
            }),
          ),
        )
      })
  }
}

///|
/// `of`: which of the first two; from 100 on, one that was looked for by this number less a hundred and is
/// made; from 200 on, one that this rule less two hundred has made for itself.
priv struct BoatNow {
  of : Int32
  mut k : Int64
  mut n : Int64
  mut st : String
  /// With what it was born, and whether a pass was made along with it.
  born : (Int64, Int64, String)
  pass : Bool
}

///|
fn BoatNow::new(
  of : Int32,
  k : Int64,
  n : Int64,
  st : String,
  pass~ : Bool = false,
) -> BoatNow {
  { of, k, n, st, born: (k, n, st), pass, }
}

///|
/// By hand: the rules one after the other, and how many passes there are. `None`: refused, or nothing may
/// come of it for another reason. `names`: which rule each of them is, where they are some of more.
fn boats_after(
  rules : Array[OnBoats],
  boats : Array[(Int64, Int64, String)],
  held : Bool,
  names~ : Array[Int32] = [],
) -> (Array[BoatNow], Int32)? {
  let mut rows = boats.mapi((i, s) => BoatNow::new(i, s.0, s.1, s.2))
  let mut passes = 0
  let mut wrong = false
  let has = (r : BoatNow) => !held || r.st != "d"
  let does = (r : BoatNow, with_ : With) => {
    match with_ {
      Nothing => ()
      Adds(v) => r.n += v
      AddsTold => r.n += 1L
      Twice => r.n += r.n
      PutTo(v) => r.n = v
      Holds => if r.st == "p" { r.st = "h" }
      Ends => if r.st == "p" || r.st == "h" { r.st = "d" }
      CastOff => {
        // What a dispatch has made it does not remove.
        if r.of > 1 {
          wrong = true
        }
        rows = rows.filter(x => !physical_equal(x, r))
      }
      Comes(k) => r.k = k
    }
  }
  for nth, one in rules {
    let taken = (k : Int64) => rows.filter(r => r.k == k && has(r))
    match one.berth {
      To(i, with_) =>
        if rows.iter().find_first(r => r.of == i) is Some(r) {
          does(r, with_)
        }
      // Each is in a bay of its own.
      Fills(i) => rows = rows.filter(r => r.of != i)
      Sure(k, with_, n) =>
        match taken(k) {
          [] => {
            let r = BoatNow::new(100 + k.to_int(), k, n, "p")
            rows.push(r)
            does(r, with_)
          }
          [r] => does(r, with_)
          _ => return None
        }
      Looks(k, with_, new) =>
        match taken(k) {
          [] => {
            let st = if new.done { "d" } else { "p" }
            rows.push(
              BoatNow::new(100 + k.to_int(), new.k, new.n, st, pass=new.pass),
            )
            if new.pass {
              passes += 1
            }
          }
          [r] => does(r, with_)
          _ => return None
        }
      New(k) => {
        let of = 200 + names.get(nth).unwrap_or(nth)
        rows.push(BoatNow::new(of, k, 9L, "p"))
      }
    }
    if wrong {
      return None
    }
  }
  Some((rows, passes))
}

///|
/// What is left behind when all is done, or that a number is another's.
fn boats_text(rows : Array[BoatNow], passes : Int32, held : Bool) -> String {
  let keys = rows.filter(r => !held || r.st != "d").map(r => r.k)
  for i, k in keys {
    if keys[i + 1:].contains(k) {
      return "refused"
    }
  }
  let out = rows.map(r => "\{r.k} \{r.n} \{r.st}")
  out.sort()
  "\{out.join(", ")} | \{passes}"
}

///|
fn boat_cells(rows : Array[BoatNow], held : Bool) -> Rows_ {
  let cells : Map[String, Cell_] = Map([])
  let born : Map[String, Cell_] = Map([])
  let keys : Map[String, String] = Map([])
  for r in rows {
    // One may be made for a number that one made before has given away again.
    let mut name = "\{r.of}"
    while cells.contains("\{name} st") {
      name += "'"
    }
    cells["\{name} k"] = N(r.k)
    cells["\{name} n"] = N(r.n)
    cells["\{name} st"] = T(r.st)
    cells["\{name} pass"] = T(if r.pass { "with a pass" } else { "" })
    if r.of >= 100 {
      born["\{name} k"] = N(r.born.0)
      born["\{name} n"] = N(r.born.1)
      born["\{name} st"] = T(r.born.2)
      born["\{name} pass"] = cells["\{name} pass"]
    }
    if !held || r.st != "d" {
      keys["\{r.k}"] = name
    }
  }
  { cells, born, keys, totals: Map([]), }
}

///|
/// What comes of it where nobody sees what the others do of whom nothing is said, empty where that is not
/// told; and why an order has to be asked for.
fn boats_together(
  rules : Array[OnBoats],
  boats : Array[(Int64, Int64, String)],
  held : Bool,
) -> (Array[String], Array[String]) {
  let before = (a, b) => {
    rules[a].place is Some(p) && rules[b].place is Some(q) && p < q
  }
  let after = (line : Array[Int32]) => {
    boats_after(line.map(i => rules[i]), boats, held, names=line).map(x => {
      boat_cells(x.0, held)
    })
  }
  let takes = (i : Int32) => {
    match rules[i].berth {
      Sure(k, _, _) => Some(("\{k}", true))
      // The row that is made has the number that was looked for, and has it as a key.
      Looks(k, _, new) if new.k == k && !(held && new.done) =>
        Some(("\{k}", false))
      _ => None
    }
  }
  let asks = has_to_ask(
    rules.length(),
    before,
    (i, _) => { rule: i, alike: false, set: None, takes: takes(i), reads: [], },
    after,
  )
  // Who comes second to a row that both make goes on with it as with one it has found, if it is a row that
  // is made where none is found. That is no longer what each does by itself.
  let found : Map[Int64, Bool] = Map([])
  for one in rules {
    let (k, goes_on) = match one.berth {
      Sure(k, _, _) => (k, true)
      Looks(k, _, _) => (k, false)
      _ => continue
    }
    let goes_on = goes_on && found.get(k).unwrap_or(true)
    guard goes_on || !found.contains(k) else { return ([], asks) }
    found[k] = goes_on
  }
  guard put_together(rules.length(), before, after) is Some(all) else {
    return (["refused"], asks)
  }
  let all = all.map(cells => {
    let rows = []
    let mut passes = 0
    for name, cell in cells {
      if name.strip_suffix(" k") is Some(row) &&
        cell is N(k) &&
        cells.get("\{row} n") is Some(N(n)) &&
        cells.get("\{row} st") is Some(T(st)) {
        rows.push(BoatNow::new(0, k, n, st))
      }
      if name.has_suffix(" pass") && cell is T("with a pass") {
        passes += 1
      }
    }
    boats_text(rows, passes, held)
  })
  (all, asks)
}

///|
fn boats_every_way(
  rules : Array[OnBoats],
  boats : Array[(Int64, Int64, String)],
  held : Bool,
) -> Array[String] {
  every_order(
    rules.length(),
    (a, b) => rules[a].place is Some(p) && rules[b].place is Some(q) && p < q,
    line => {
      match boats_after(line.map(i => rules[i]), boats, held) {
        Some((rows, passes)) => boats_text(rows, passes, held)
        None => "refused"
      }
    },
  )
}

///|
async fn boats_by_engine(
  store : @app.Store,
  rules : Array[OnBoats],
  boats : Array[(Int64, Int64, String)],
  held : Bool,
  tries? : Tries,
) -> (String, Bool) {
  let d_pen = boats_with(held)
  let d = d_pen.entity()
  let m = @m.module_(
    "harbour",
    [bay.part(), pass.part(), d.part(), moor.part()],
    wires=w => {
      w.when_asked(moor, (i, _) => rules.map(r => r.step(d_pen, i, held)))
    },
  )
  let trial = opened([m], store)
  let bays = []
  for _ in 0..<3 {
    bays.push(trial.seed(bay, [@trial.holds(bay.f.x, 0L)]))
  }
  let ids = []
  for i, s in boats {
    ids.push(
      trial.seed(d, [
        @trial.holds(d.f.bay, Some(bays[i])),
        @trial.holds(d.f.k, s.0),
        @trial.holds(d.f.n, s.1),
        @trial.holds(d.f.st, St::of(s.2)),
      ]),
    )
  }
  let got = outcome(
    trial,
    async fn() {
      ignore(
        trial
        .app()
        .dispatch(moor, by=trial.door().system("c"), [
          moor.f.a.to(ids[0]),
          moor.f.b.to(ids[1]),
          moor.f.bay_a.to(bays[0]),
          moor.f.bay_b.to(bays[1]),
          moor.f.quay.to(bays[2]),
          moor.f.one.to(1L),
        ]),
      )
    },
    async fn() {
      let rows = found(
          trial,
          "SELECT \"k\", \"n\", \"st\" FROM \{@names.table("Boat")}",
        )
        .split(", ")
        .map(x => x.to_owned())
        .to_array()
      rows.sort()
      let passes = found(trial, "SELECT count(*) FROM \{@names.table("Pass")}")
      "\{rows.join(", ")} | \{passes}"
    },
  )
  let old = trial.layer_notes().filter(n => n.contains("goes by what was"))
  // Whoever makes the row with the key it has looked for has to meet all that change who has it. One that
  // makes another row goes by who had it, like one that makes none.
  let of_key = if rules.iter().any(r => r.berth.makes_another(held)) {
    []
  } else {
    old.filter(n => n.contains("a key of"))
  }
  let late = held_late(trial, tries?)
  trial.close()
  let got = if nothing_done(got) { "refused" } else { got }
  (
    if of_key is [one, ..] {
      "BROKEN \{one}; it came to \{got}"
    } else {
      "\{got}\{late}"
    },
    old is [_, ..],
  )
}

///|
async test "rules that take a row by its key or make it, at random" {
  let tries = Tries::new("boats")
  for seed in tries.seeds() {
    let dice = Dice::new(seed, 131UL)
    let held = dice.roll(2) == 0
    let said = dice.roll(3)
    // Now and then nobody asks how a boat is, so that nothing is gone by but the keys.
    let asks = dice.roll(2) == 0
    let k = () => 1L + dice.roll(3).to_int64()
    let deed = () => {
      match dice.roll(if asks { 11 } else { 8 }) {
        0 | 1 => With::Nothing
        2 | 3 => Adds(1L)
        4 => Adds(2L)
        5 => PutTo(dice.roll(2).to_int64())
        6 => Comes(k())
        7 => if dice.roll(3) == 0 { CastOff } else { AddsTold }
        8 => Holds
        9 => Ends
        _ => Twice
      }
    }
    // Few values, so that two often do the same.
    let shared = deed()
    let shared_k = k()
    let rules : Array[OnBoats] = Array::makei(2 + dice.roll(2), i => {
      let number = if dice.roll(3) == 0 { k() } else { shared_k }
      let found = if dice.roll(3) == 0 { deed() } else { shared }
      let n = if dice.roll(4) == 0 { 7L } else { 0L }
      let berth : Berth = match dice.roll(10) {
        0 => To(dice.roll(2), Ends)
        1 => To(dice.roll(2), CastOff)
        2 => To(dice.roll(2), Comes(number))
        3 => Fills(dice.roll(2))
        4 => New(number)
        5 | 6 if !held => Sure(number, found, n)
        _ =>
          Looks(number, found, {
            k: if dice.roll(6) == 0 {
              k()
            } else {
              number
            },
            n,
            told: dice.roll(4) == 0,
            done: dice.roll(8) == 0,
            pass: dice.roll(4) == 0,
          })
      }
      {
        berth,
        place: if said == 0 {
          Some(i)
        } else if said == 1 && dice.roll(2) == 0 {
          Some(dice.roll(2))
        } else {
          None
        },
      }
    })
    if dice.roll(2) == 0 {
      rules.rev_in_place()
    }
    let st = () => ["p", "p", "h", "d"][dice.roll(4)]
    let boats = [
      (1L, dice.roll(3).to_int64(), st()),
      (2L, dice.roll(3).to_int64(), st()),
    ]
    let got = tries.on(store => {
      boats_by_engine(store, rules, boats, held, tries~)
    })
    let (together, asks) = boats_together(rules, boats, held)
    ignore(
      tries.compare(
        got,
        boats_every_way(rules, boats, held),
        said=said == 0,
        together~,
        asks~,
        "\{seed} [\{rules.map(r => r.t()).join("; ")}] boats \{@debug.to_string(boats)} \{if held { "while held" } else { "always" }}",
      ),
    )
  }
  tries.ends([
    "all said: done", "all said: refused", "free: done", "free: refused", "free: needs an order",
  ])
}
