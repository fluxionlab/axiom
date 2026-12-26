// The same with programs that are made up: up to three layers of rules that add things, make them another or
// let them grow, something that refuses after each layer or not, and the decision going by any of the sets.
// Whether it has to stop is worked out from all the states the things have gone through, by itself.

///|
/// What one of the rules does. The thing is told by its `n`.
priv enum Does {
  Adds(Int64, m~ : Int64, kind~ : Int64)
  Makes(Int64, m~ : Int64)
  Grows(Int64)
  Sorts(Int64, kind~ : Int64)
}

///|
/// Which things: all of them, those with this `m`, or those of this kind.
priv enum Which {
  All
  WithM(Int64)
  OfKind(Int64)
}

///|
priv struct Seen {
  m : Int64
  kind : Int64
}

///|
fn Seen::row(self : Seen, i : Int32) -> (String, String, @plan.Cells) {
  let cells : @plan.Cells = Map([])
  cells["box"] = Text("b1")
  cells["kind"] = Int(self.kind)
  cells["n"] = Int((i + 1).to_int64())
  cells["m"] = Int(self.m)
  cells["at"] = Int(0L)
  cells["state"] = Text("New")
  ("Thing", "t\{i}", cells)
}

///|
fn Which::has(self : Which, one : Seen?) -> Bool {
  guard one is Some(one) else { return false }
  match self {
    All => true
    WithM(m) => one.m == m
    OfKind(kind) => one.kind == kind
  }
}

///|
fn Which::plan(self : Which) -> @plan.Ast {
  match self {
    All => yes
    WithM(m) => same(of_line("m"), number(m))
    OfKind(kind) => same(of_line("kind"), number(kind))
  }
}

///|
priv struct MadeUp {
  /// The `m` and the kind of those that are there: the first has `n` 1.
  there : Array[Seen]
  read : Which
  ready : Which
  layers : Array[Array[Does]]
  /// What is asked for when each layer is done, and at the very end.
  asks : Array[String?]
}

///|
/// What makes this thing one of those; None where they all are.
fn toward(which : Which, n : Int64) -> Does? {
  match which {
    All => None
    WithM(m) => Some(Makes(n, m~))
    OfKind(kind) => Some(Sorts(n, kind~))
  }
}

///|
fn made_up(random : (Int32) -> Int32) -> MadeUp {
  let small = () => random(3).to_int64()
  let which = () => {
    match random(4) {
      0 => All
      1 => OfKind(random(2).to_int64())
      _ => WithM(small())
    }
  }
  let (read, ready) = (which(), which())
  // Often one that makes it fit what the decision has read, or what `ready` counts.
  let aimed = () => {
    match (random(3), read, ready) {
      (0, WithM(m), _) | (1, _, WithM(m)) => m
      _ => small()
    }
  }
  let there = Array::makei(2, _ => Seen::{
    m: small(),
    kind: random(2).to_int64(),
  })
  let layers = Array::makei(3, layer => {
    Array::makei(1 + random(2), i => {
      let old = 1L + random(2).to_int64()
      // The first of a layer is the one that the next layer comes back to.
      match random(if i == 0 { 5 } else { 7 }) {
        0 | 1 =>
          Adds(
            (10 * (layer + 1) + i).to_int64(),
            m=small(),
            kind=random(2).to_int64(),
          )
        2 | 3 | 5 | 6 => {
          // One that the layer before may have added.
          let n = if layer > 0 && random(3) > 0 {
            (10 * layer).to_int64()
          } else {
            old
          }
          if random(3) == 0 {
            Sorts(n, kind=random(2).to_int64())
          } else {
            Makes(n, m=aimed())
          }
        }
        _ => Grows(old)
      }
    })
  })
  let ask = () => {
    match random(7) {
      0 => Some("things")
      1 | 2 | 3 => Some("ready")
      4 => Some("total")
      5 => Some("best")
      _ => None
    }
  }
  let last = if random(2) == 0 { None } else { ask() }
  let asks = [ask(), ask(), last]
  // One layer makes a thing fit what the decision has read, then `ready` is asked for, and the next layer
  // makes it one of those that `ready` counts. That comes up by itself only once in a thousand times.
  if random(5) == 0 &&
    toward(read, 1L) is Some(_) &&
    toward(ready, 1L) is Some(_) {
    let from = random(2)
    let n = if from == 0 {
      1L
    } else {
      layers[0][0] = Adds(10L, m=small(), kind=random(2).to_int64())
      10L
    }
    layers[from].push(toward(read, n).unwrap())
    layers[from + 1].push(toward(ready, n).unwrap())
    asks[from] = Some("ready")
    asks[from + 1] = None
  }
  { there, read, ready, layers, asks, }
}

///|
fn MadeUp::program(
  self : MadeUp,
  reads : Array[@plan.GuardedPlan],
) -> @plan.Program {
  let steps = self.layers.mapi((layer, all) => {
    let of : @plan.Ast = if layer == 0 { the_box } else { IdOf(Event) }
    let host : @plan.HostPlan = if layer == 0 { named } else { At(OwnRow) }
    let out = all.mapi((i, does) => {
      let the = (n : Int64, column : String, value : @plan.Ast) => {
        step(
          "r\{layer}\{i}",
          "Thing",
          things(same(of_thing("n"), number(n)), of~, with_new=true),
          [Set(put(column, value))],
        )
      }
      let one = match does {
        Adds(n, m~, kind~) =>
          step("r\{layer}\{i}", "Box", host, [
            new_thing(of, number(n), kind~, m~),
          ])
        Makes(n, m~) => the(n, "m", number(m))
        Sorts(n, kind~) => the(n, "kind", number(kind))
        Grows(n) => the(n, "m", plus(of_thing("m"), number(1L)))
      }
      stands(one, i)
    })
    if layer < 2 {
      let (from, to) = if layer == 0 {
        ("Open", "Full")
      } else {
        ("Full", "Shut")
      }
      out.push(
        stands(
          step("goes on \{layer}", "Box", host, [
            Moves(
              column="state",
              from=[from],
              to~,
              or_refuse=Some(refusal("on")),
            ),
          ]),
          9,
        ),
      )
    }
    out
  })
  let gates = []
  for i, state in ["Full", "Shut"] {
    if self.asks[i] is Some(column) {
      gates.push(@plan.GatePlan::{
        column: "state",
        state,
        cond: at_most(column, 999L).cond,
        or_refuse: refusal("never"),
      })
    }
  }
  let on = (state : String, steps : Array[@plan.StepPlan]) => @plan.WirePlan::{
    on: Enters(entity="Box", column="state", state~),
    steps,
    after: [],
  }
  let program = ready_counts(
    boxes(
      steps[0],
      reads~,
      gates~,
      checks=match self.asks[2] {
        Some(column) => [at_most(column, 999L)]
        None => []
      },
      wires=[on("Full", steps[1]), on("Shut", steps[2])],
    ),
    self.ready.plan(),
  )
  // Elsewhere the kind of a thing never changes.
  whole({
    ..program,
    entities: program.entities.map(entity => {
      guard entity.name == "Thing" else { entity }
      {
        ..entity,
        columns: entity.columns.map(c => {
          if c.name == "kind" {
            { ..c, how: Mutable, }
          } else {
            c
          }
        }),
      }
    }),
  })
}

///|
/// All the states the things go through, by their `n`; and after which of them something is asked for.
fn MadeUp::states(
  self : MadeUp,
) -> (Array[Map[Int64, Seen]], Array[(Int32, String)]) {
  let now : Map[Int64, Seen] = Map([])
  for i, one in self.there {
    now[(i + 1).to_int64()] = one
  }
  let states = [now.copy()]
  let asked = []
  for i, layer in self.layers {
    for does in layer {
      match does {
        Adds(n, m~, kind~) => now[n] = { m, kind, }
        Makes(n, m~) => if now.get(n) is Some(one) { now[n] = { ..one, m, } }
        Sorts(n, kind~) =>
          if now.get(n) is Some(one) {
            now[n] = { ..one, kind, }
          }
        Grows(n) =>
          if now.get(n) is Some(one) {
            now[n] = { ..one, m: one.m + 1L, }
          }
      }
      states.push(now.copy())
    }
    if self.asks[i] is Some(column) {
      asked.push((states.length() - 1, column))
    }
  }
  (states, asked)
}

///|
/// Which a total counts; none where it is the value of one of them only.
fn MadeUp::counted(self : MadeUp, column : String) -> Which? {
  match column {
    "things" | "total" => Some(All)
    "ready" => Some(self.ready)
    _ => None
  }
}

///|
/// Whether it has to stop, by what is left that nobody has looked at again. What has come up is counted in
/// `met`.
fn MadeUp::has_to_stop(self : MadeUp, met : Map[String, Int32]) -> Bool {
  let meets = (what : String) => met[what] = met.get_or_default(what, 0) + 1
  let (states, asked) = self.states()
  let end = states.length() - 1
  let always = (from : Int32, holds : (Map[Int64, Seen]) -> Bool) => {
    states[from:].iter().all(holds)
  }
  let mut stops = false
  let added = []
  for n, one in states[end] {
    if self.read.has(states[0].get(n)) {
      // The decision has gone by its `m`.
      guard states[0].get(n) is Some(first) && first.m != one.m else {
        continue
      }
      let mut last = -1
      let mut at = 0
      for layer in self.layers {
        for does in layer {
          at += 1
          if does is Grows(x) && x == n {
            last = at
          }
        }
      }
      // What puts a number there says nothing of the one from before.
      guard last >= 0 else {
        meets("one of them is given another number")
        continue
      }
      let after = asked.filter(a => a.0 >= last)
      let looks = after.any(a => {
        let goes_by_m = a.1 == "total" ||
          (a.1 == "ready" && self.ready is WithM(_))
        goes_by_m &&
        self.counted(a.1) is Some(which) &&
        (
          always(a.0, s => which.has(s.get(n))) ||
          (!which.has(Some(one)) && which.has(Some(first)))
        )
      })
      if looks {
        meets("one of them has grown, and is counted after that")
      } else {
        stops = true
        meets(
          if after is [] {
            "one of them has grown, and nothing is asked for: stops"
          } else {
            "one of them has grown, and what is asked for says nothing of it: stops"
          },
        )
      }
      continue
    }
    guard self.read.has(Some(one)) else { continue }
    let mut since = end
    while since > 0 && self.read.has(states[since - 1].get(n)) {
      since -= 1
    }
    let after = asked.filter(a => a.0 >= since)
    let counted = after.any(a => {
      self.counted(a.1) is Some(which) && always(a.0, s => which.has(s.get(n)))
    })
    let who = if states[0].contains(n) {
      "one that was there comes to fit"
    } else if states[since].contains(n) &&
      since > 0 &&
      states[since - 1].contains(n) {
      "a new one comes to fit later"
    } else {
      "a new one fits at once"
    }
    if counted {
      meets("\{who}, and is counted after that")
    } else {
      stops = true
      let why = if after is [] {
        "nothing is asked for"
      } else if after.any(a => {
          self.counted(a.1) is Some(which) && which.has(Some(one))
        }) {
        "it is counted only after that is asked for"
      } else if after.any(a => self.counted(a.1) is Some(_)) {
        "what is asked for leaves it out"
      } else {
        "what is asked for is the number of one"
      }
      meets("\{who}, and \{why}: stops")
    }
    added.push((since, counted))
  }
  for i, one in added {
    for other in added[i + 1:] {
      let (first, second) = if one.0 <= other.0 {
        (one, other)
      } else {
        (other, one)
      }
      let between = asked.any(a => a.0 >= first.0 && a.0 < second.0)
      let word = (yes : Bool) => if yes { "counted" } else { "not" }
      meets(
        "two more, \{if between { "asked for between" } else { "nothing between" }}: the first \{word(first.1)}, the second \{word(second.1)}",
      )
    }
  }
  stops
}

///|
/// What the check is there for. Each has to have come up, or it has shown nothing.
fn have_to_come_up() -> Array[String] {
  let out = [
    "one of them has grown, and is counted after that", "one of them has grown, and nothing is asked for: stops",
    "one of them has grown, and what is asked for says nothing of it: stops",
  ]
  for
    who in [
      "a new one fits at once", "a new one comes to fit later", "one that was there comes to fit",
    ] {
    out.push("\{who}, and is counted after that")
    for
      why in [
        "nothing is asked for", "it is counted only after that is asked for", "what is asked for leaves it out",
        "what is asked for is the number of one",
      ] {
      out.push("\{who}, and \{why}: stops")
    }
  }
  for between in ["asked for between", "nothing between"] {
    for first in ["counted", "not"] {
      for second in ["counted", "not"] {
        out.push(
          "two more, \{between}: the first \{first}, the second \{second}",
        )
      }
    }
  }
  out
}

///|
async test "made up: it stops where one more or another one has not been counted since, and nowhere else" {
  let number = (name : String, otherwise : Int32) => {
    match @driver.get_env(name) {
      Some(n) => n.iter().fold(init=0, (sum, c) => sum * 10 + (c.to_int() - 48))
      None => otherwise
    }
  }
  let many = number("AXIOM_RANDOM_MANY", 1000)
  let first = number("AXIOM_RANDOM_FIRST", 1)
  let met : Map[String, Int32] = Map([])
  let mut stopped = 0
  let mut through = 0
  for seed in first..<(first + many) {
    let mut state = 88172645463325252UL ^
      ((seed + 1).to_uint64() * 2654435761UL)
    let random = (below : Int32) => {
      state = state ^ (state << 13)
      state = state ^ (state >> 7)
      state = state ^ (state << 17)
      ((state >> 11) % below.to_uint64()).to_int()
    }
    for _ in 0..<5 {
      ignore(random(2))
    }
    let one = made_up(random)
    let (reads, codes) = by_things(Some(one.read.plan()))
    let mut how = ""
    @trial.on_sqlite(one.program(reads), codes, async fn(bench) {
      plainly(async fn() {
        bench.seed(
          [
            people[0],
            (
              "Box",
              "b1",
              Map([("sum", Int(0L)), ("note", Int(0L)), ("state", Text("Open"))]),
            ),
            ..one.there.mapi((i, t) => t.row(i)),
          ],
        )
        how = end_of(
          bench.engine,
          Asked(
            interaction="Go",
            by=by_user("ann"),
            cells=Map([("box", Text("b1")), ("x", Int(2L)), ("y", Int(3L))]),
            seen=Map([]),
          ),
        )
      })
    })
    let stops = one.has_to_stop(met)
    if stops {
      stopped += 1
    } else {
      through += 1
    }
    let right = if stops { how.contains("it went by") } else { how == "done" }
    guard right else {
      fail(
        "seed \{seed}: it ends with \{how}, and has to \{if stops { "stop" } else { "go through" }}",
      )
    }
  }
  let told = met.to_array()
  told.sort_by((a, b) => b.1.compare(a.1))
  if @driver.get_env("AXIOM_RANDOM_MANY") is Some(_) {
    for one in told {
      println("TALLY \{one.0} = \{one.1}")
    }
    println("TALLY stopped = \{stopped}")
    println("TALLY went through = \{through}")
    println("TALLY seeds gone through = \{many}")
  }
  assert_eq(stopped + through, many)
  if many >= 1000 {
    assert_eq(have_to_come_up().filter(what => !met.contains(what)), [])
  }
}
