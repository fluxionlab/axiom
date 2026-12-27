// The same with programs that are made up: up to three layers of rules that add things, make them another or
// let them grow, something that refuses after each layer or not, and the decision going by any of the sets.
// Things go too, others are made with the number of one that is gone, two rules find or make the same one, and a
// new one is made another by a rule it causes itself. A rule goes through all of them or one, and would refuse; and
// whoever asks leaves, which erases what is his of the things when all is done. The decision may go by one number of
// the box as well, which rules work out anew from what it was, or which counts the things. Whether it has to stop is
// worked out from all the states the things have gone through, by itself.

///|
/// What one of the rules does. The thing is told by its `n`.
priv enum Does {
  Adds(Int64, m~ : Int64, kind~ : Int64)
  Makes(Int64, m~ : Int64)
  Grows(Int64)
  Sorts(Int64, kind~ : Int64)
  Removes(Int64)
  /// The one with this number is found, or made; and then it has this `m`.
  Finds(Int64, m~ : Int64, kind~ : Int64)
  /// All there are, or this one, are gone through, and one with too great an `m` would be refused.
  Looks(Int64?)
  /// The sum of the box becomes another number.
  Sums(From)
  /// Whoever asks leaves. When all is done, what is said of his things is erased.
  Leaves
}

///|
/// What the new sum is worked out from: the old one, read of the row itself, or of what has caused the rule and is
/// that very row or leads to it, or as it was before that; or nothing of it, a number or how many things there are.
#derive(Eq)
priv enum From {
  OfItself
  OfTheCause
  AsItWas
  OfNothing
  OfAnother
}

///|
/// Which things: all of them, those with this `m`, or those of this kind.
priv enum Which {
  All
  WithM(Int64)
  OfKind(Int64)
  /// Those of which what was said is erased.
  Erased
  /// There is never one.
  Nobody
}

///|
priv struct Seen {
  n : Int64
  m : Int64
  kind : Int64
  /// Whether it is of whoever asks, and something is said of it that is his.
  his : Bool
  erased : Bool
}

///|
fn Seen::row(self : Seen) -> (String, String, @plan.Cells) {
  let cells : @plan.Cells = Map([])
  cells["box"] = Text("b1")
  cells["kind"] = Int(self.kind)
  cells["n"] = Int(self.n)
  cells["m"] = Int(self.m)
  cells["at"] = Int(0L)
  cells["state"] = Text("New")
  cells["owner"] = Text(if self.his { "ann" } else { "bob" })
  cells["said"] = Text("a word")
  ("Thing", "t\{self.n}", cells)
}

///|
fn Which::has(self : Which, one : Seen?) -> Bool {
  guard one is Some(one) else { return false }
  match self {
    All => true
    WithM(m) => one.m == m
    OfKind(kind) => one.kind == kind
    Erased => one.erased
    Nobody => false
  }
}

///|
fn Which::plan(self : Which) -> @plan.Ast {
  match self {
    All => yes
    Nobody => same(of_line("n"), number(-1L))
    WithM(m) => same(of_line("m"), number(m))
    OfKind(kind) => same(of_line("kind"), number(kind))
    Erased =>
      Apply(UnlessErased(true), [
        cell(Line, "Thing", "said", Opt(private_words)),
        Lit(Bool(false)),
      ])
  }
}

///|
/// Every new thing gets this `m`, or becomes one of this kind.
priv enum Own {
  Gets(Int64)
  Becomes(Int64)
}

///|
priv struct MadeUp {
  /// The `m` and the kind of those that are there: the first has `n` 1.
  there : Array[Seen]
  read : Which
  /// What it goes by besides: this one number of the box.
  one : String?
  ready : Which
  layers : Array[Array[Does]]
  /// What a new one causes itself, when the layer after the one that has made it is done.
  own : Own?
  /// What is asked for when each layer is done, and at the very end.
  asks : Array[String?]
}

///|
/// What makes this thing one of those; None where they all are.
fn toward(which : Which, n : Int64) -> Does? {
  match which {
    All | Erased | Nobody => None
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
  let leaves = random(4) == 0
  let looks = random(3) == 0
  // Those that are there are of a kind that no new one is born with.
  let apart = looks && random(3) > 0
  let ready = if leaves && random(2) == 0 { Erased } else { which() }
  let read = if leaves && random(3) > 0 {
    Erased
  } else if apart {
    OfKind(2L)
  } else {
    which()
  }
  // Often one that makes it fit what the decision has read, or what `ready` counts.
  let aimed = () => {
    match (random(3), read, ready) {
      (0, WithM(m), _) | (1, _, WithM(m)) => m
      _ => small()
    }
  }
  let there = Array::makei(2, i => Seen::{
    n: (i + 1).to_int64(),
    m: small(),
    kind: if apart {
      2L
    } else {
      random(2).to_int64()
    },
    his: random(2) == 0,
    erased: false,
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
  if random(3) == 0 {
    // One of those that are there goes, and later a rule finds one with its number, or makes it.
    let n = 1L + random(2).to_int64()
    let from = random(3)
    if random(2) == 0 {
      layers[from].push(Makes(n, m=aimed()))
    }
    layers[from].push(Removes(n))
    if random(2) == 0 {
      layers[from + random(3 - from)].push(
        Finds(n, m=aimed(), kind=random(2).to_int64()),
      )
    }
  }
  if random(3) == 0 {
    for _ in 0..<2 {
      layers[random(3)].push(Finds(77L, m=aimed(), kind=random(2).to_int64()))
    }
  }
  // In, out and in once more, within one layer.
  if read is WithM(m) && random(4) == 0 {
    let layer = random(3)
    let n = 1L + random(2).to_int64()
    layers[layer].append([Makes(n, m~), Makes(n, m=m + 1L), Makes(n, m~)])
  }
  if looks {
    // One of those that are there grows, and that one is gone through once more, or all, or the other.
    let n = 1L + random(2).to_int64()
    let from = random(3)
    layers[from].push(Grows(n))
    for _ in 0..<(1 + random(2)) {
      layers[from + random(3 - from)].push(
        Looks(
          match random(6) {
            0 | 1 => None
            2 | 3 | 4 => Some(n)
            _ => Some(3L - n)
          },
        ),
      )
    }
  }
  if leaves {
    let layer = random(3)
    layers[layer].insert(random(layers[layer].length() + 1), Leaves)
  }
  let one = match random(14) {
    0 | 1 => Some("sum")
    2 => Some("things")
    3 => Some("total")
    4 => Some("ready")
    _ => if leaves && random(3) == 0 { Some("ready") } else { None }
  }
  if one is Some(column) {
    if column == "sum" {
      for _ in 0..<(1 + random(2)) {
        let layer = random(3)
        let from = [OfItself, OfTheCause, AsItWas, OfNothing, OfAnother][random(
            5,
          )]
        layers[layer].insert(random(layers[layer].length() + 1), Sums(from))
      }
    }
    if random(2) == 0 {
      asks[random(3)] = Some(column)
    }
  }
  // Often nothing but the one number can have become another.
  let read = if one is Some(_) && random(3) > 0 { Nobody } else { read }
  let own = match random(8) {
    0 => Some(Gets(aimed()))
    1 => Some(Becomes(random(2).to_int64()))
    _ => None
  }
  {
    there,
    read,
    one,
    ready,
    layers: without_made_and_removed(layers),
    own,
    asks,
  }
}

///|
/// Nothing that a dispatch has made is removed by it: that is refused, and is another matter.
fn without_made_and_removed(layers : Array[Array[Does]]) -> Array[Array[Does]] {
  let there = [1L, 2L]
  let gone = []
  layers.map(layer => {
    layer.map(does => {
      match does {
        Removes(n) if !gone.contains(n) && there.contains(n) => {
          gone.push(n)
          does
        }
        Removes(n) => Grows(n)
        _ => does
      }
    })
  })
}

///|
/// More than any of the numbers comes to.
let too_many : Int64 = 1L << 50

///|
fn MadeUp::program(
  self : MadeUp,
  reads : Array[@plan.GuardedPlan],
) -> @plan.Program {
  let steps = self.layers.mapi((layer, all) => {
    let of : @plan.Ast = if layer == 0 { the_box } else { IdOf(Event) }
    let host : @plan.HostPlan = if layer == 0 { named } else { At(OwnRow) }
    let whose = put("owner", MineId)
    let said = put("said", Lit(Text("a word")))
    let out = all.mapi((i, does) => {
      let the = (n : Int64, column : String, value : @plan.Ast) => {
        step(
          "r\{layer}\{i}",
          "Thing",
          things(same(of_line("n"), number(n)), of~, with_new=true),
          [Set(put(column, value))],
        )
      }
      let one = match does {
        Adds(n, m~, kind~) => {
          guard new_thing(of, number(n), kind~, m~) is Born(entity~, cells) else {
            abort("it is no birth")
          }
          step("r\{layer}\{i}", "Box", host, [
            Born(entity~, [..cells, whose, said]),
          ])
        }
        Looks(n) => {
          let which : @plan.Ast = match n {
            Some(n) => same(of_line("n"), number(n))
            None => yes
          }
          {
            ..step(
              "r\{layer}\{i}",
              "Thing",
              things(which, of~, with_new=true),
              [],
            ),
            arms: [
              {
                if_: When(Apply(AtMost, [number(999L), of_thing("m")])),
                then: Refuse(refusal("too_much")),
              },
              { if_: Otherwise, then: Skip(Some("it is fine")), },
            ],
          }
        }
        Sums(from) => {
          // No two of them add up to the same.
          let more = number(1L << (layer * 10 + i))
          let value = match from {
            OfItself => plus(of_box("sum"), more)
            OfTheCause | AsItWas if layer == 0 =>
              plus(
                cell(Event, "Go", "sum", Int, hops=[hop("box", "Box")]),
                more,
              )
            OfTheCause => plus(cell(Event, "Box", "sum", Int), more)
            AsItWas => plus(cell(Was, "Box", "sum", Int), more)
            OfNothing => plus(number(1L << 40), more)
            OfAnother => plus(of_box("things"), plus(number(1L << 41), more))
          }
          step("r\{layer}\{i}", "Box", host, [Set(put("sum", value))])
        }
        Leaves =>
          step(
            "r\{layer}\{i}",
            "User",
            At(ById(MineId, missing=Some(Refuse(refusal("nobody"))))),
            [
              Moves(
                column="standing",
                from=["Active"],
                to="Left",
                or_refuse=Some(refusal("gone")),
              ),
            ],
          )
        Makes(n, m~) => the(n, "m", number(m))
        Sorts(n, kind~) => the(n, "kind", number(kind))
        Grows(n) => the(n, "m", plus(of_thing("m"), number(1L)))
        Removes(n) =>
          step(
            "r\{layer}\{i}",
            "Thing",
            things(same(of_line("n"), number(n)), of~, with_new=true),
            [Remove],
          )
        Finds(n, m~, kind~) =>
          step(
            "r\{layer}\{i}",
            "Thing",
            At(
              OrBorn(key=0, [put("box", of), put("n", number(n))], rest=[
                put("kind", number(kind)),
                put("m", number(m)),
                put("at", number(0L)),
                put("state", Lit(Choice("New"))),
                whose,
                said,
              ]),
            ),
            [Set(put("m", number(m)))],
          )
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
          41,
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
        cond: at_most(column, too_many).cond,
        or_refuse: refusal("never"),
      })
    }
  }
  let on = (state : String, steps : Array[@plan.StepPlan]) => @plan.WirePlan::{
    on: Enters(entity="Box", column="state", state~),
    steps,
  }
  let own = match self.own {
    None => []
    Some(own) => {
      let set = match own {
        Gets(m) => put("m", number(m))
        Becomes(kind) => put("kind", number(kind))
      }
      [on_new([stands(step("own", "Thing", At(OwnRow), [Set(set)]), 40)])]
    }
  }
  let program = ready_counts(
    boxes(
      steps[0],
      reads~,
      gates~,
      checks=match self.asks[2] {
        Some(column) => [at_most(column, too_many)]
        None => []
      },
      wires=[on("Full", steps[1]), on("Shut", steps[2]), ..own],
    ),
    self.ready.plan(),
  )
  // Elsewhere the kind of a thing never changes.
  whole({
    ..program,
    limits: program.limits.map(limits => {
      guard limits.entity == "Thing" else { limits }
      {
        ..limits,
        keys: [
          {
            columns: ["box", "n"],
            while_: None,
            or_refuse: refusal("taken"),
            replays: false,
            gives_back: [],
            pair: false,
            itself: None,
          },
        ],
      }
    }),
    entities: program.entities.map(entity => {
      if entity.name == "User" {
        return left_behind
      }
      guard entity.name == "Thing" else { entity }
      {
        ..entity,
        columns: [
          ..entity.columns.map(c => {
            if c.name == "kind" {
              { ..c, how: Mutable, }
            } else {
              c
            }
          }),
          column("owner", Id("User"), Link),
          column(
            "said",
            Opt(private_words),
            Mutable,
            owners=of_the_owner("Thing", []),
          ),
        ],
      }
    }),
  })
}

///|
/// The decision goes by this one number of the box as well.
fn MadeUp::reads_one(
  self : MadeUp,
  reads : Array[@plan.GuardedPlan],
  codes : @code.Codes,
) -> (Array[@plan.GuardedPlan], @code.Codes) {
  guard self.one is Some(column) &&
    codes.get(Decide("Go")) is Some(Decide(decides)) else {
    return (reads, codes)
  }
  let nth = reads.length()
  (
    [..reads, One(entity="Box", key=None, columns=[column], as_read=[])],
    Map::from_array([
      (
        @plan.CodeKey::Decide("Go"),
        @code.Code::Decide(async fn(port, told) {
          guard told["box"] is Text(id) else { fail("there is no box") }
          ignore(port.one(nth, id))
          decides(port, told)
        }),
      ),
    ]),
  )
}

///|
/// What the things go through. Each has an id here that is no other's, as numbers are given again.
priv struct States {
  all : Array[Map[Int32, Seen]]
  /// After which of them something is asked for, and what.
  asked : Array[(Int32, String)]
  /// By which of them a thing has last grown.
  grew : Map[Int32, Int32]
  /// Those that one rule has made and another found.
  shared : Array[Int32]
  /// The states that a thing has come to by what it has caused itself.
  by_itself : Array[(Int32, Int32)]
  /// Which things are gone through: where the layer begins that does it, and where it is done. What another rule
  /// of that layer has done before it counts as done after it: it stops where it need not, and never the other way.
  looks : Array[(Int32, Int32, Array[Int32])]
  /// By which of them the sum has last become another because of what it was; and whether it was given another.
  mut summed : Int32?
  mut given : Bool
  /// The one that the erasing leads to.
  mut erased : Int32?
  /// Where each layer begins.
  begins : Array[Int32]
}

///|
fn MadeUp::states(self : MadeUp) -> States {
  let now : Map[Int32, Seen] = Map([])
  for i, one in self.there {
    now[i] = one
  }
  let out = States::{
    all: [now.copy()],
    asked: [],
    grew: Map([]),
    shared: [],
    by_itself: [],
    looks: [],
    summed: None,
    given: false,
    erased: None,
    begins: [],
  }
  let mut next = 100
  let mut left = false
  let new_one = (n : Int64, m : Int64, kind : Int64) => Seen::{
    n,
    m,
    kind,
    his: true,
    erased: false,
  }
  let with_ = (n : Int64) => {
    now.to_array().search_by(x => x.1.n == n).map(i => now.to_array()[i].0)
  }
  // What each layer has made.
  let made : Array[Array[Int32]] = []
  let own = (layer : Int32) => {
    guard self.own is Some(own) && layer > 0 else { return }
    for id in made[layer - 1] {
      guard now.get(id) is Some(one) else { continue }
      now[id] = match own {
        Gets(m) => { ..one, m, }
        Becomes(kind) => { ..one, kind, }
      }
      out.all.push(now.copy())
      out.by_itself.push((id, out.all.length() - 1))
    }
  }
  for i, layer in self.layers {
    made.push([])
    out.begins.push(out.all.length())
    for does in layer {
      match does {
        Leaves => left = true
        Sums(OfNothing | OfAnother) => out.given = true
        Sums(_) => out.summed = Some(out.all.length())
        Looks(n) => {
          let ids = []
          for id, one in now {
            if n is None || n == Some(one.n) {
              ids.push(id)
            }
          }
          out.looks.push((out.begins[i], out.all.length(), ids))
        }
        Adds(n, m~, kind~) => {
          now[next] = new_one(n, m, kind)
          made[i].push(next)
          next += 1
        }
        Finds(n, m~, kind~) =>
          match with_(n) {
            Some(id) => {
              now[id] = { ..now[id], m, }
              if id >= 100 && !out.shared.contains(id) {
                out.shared.push(id)
              }
            }
            None => {
              now[next] = new_one(n, m, kind)
              made[i].push(next)
              next += 1
            }
          }
        Makes(n, m~) => if with_(n) is Some(id) { now[id] = { ..now[id], m, } }
        Sorts(n, kind~) =>
          if with_(n) is Some(id) {
            now[id] = { ..now[id], kind, }
          }
        Grows(n) =>
          if with_(n) is Some(id) {
            now[id] = { ..now[id], m: now[id].m + 1L, }
            out.grew[id] = out.all.length()
          }
        Removes(n) => if with_(n) is Some(id) { now.remove(id) }
      }
      out.all.push(now.copy())
    }
    own(i)
    if i < 2 && self.asks[i] is Some(column) {
      out.asked.push((out.all.length() - 1, column))
    }
  }
  out.begins.push(out.all.length())
  own(3)
  if left {
    for id, one in now.copy() {
      if one.his {
        now[id] = { ..one, erased: true, }
      }
    }
    out.erased = Some(out.all.length())
    out.all.push(now.copy())
  }
  if self.asks[2] is Some(column) {
    out.asked.push((out.all.length() - 1, column))
  }
  out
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
/// This number of the box, of these things.
fn MadeUp::comes_to(
  self : MadeUp,
  column : String,
  things : Map[Int32, Seen],
) -> Int64 {
  guard self.counted(column) is Some(which) else { return 0L }
  let mut out = 0L
  for _, one in things {
    if which.has(Some(one)) {
      out += if column == "total" { one.m } else { 1L }
    }
  }
  out
}

///|
/// Whether it has to stop for the one number the decision has gone by.
fn MadeUp::one_has_to_stop(self : MadeUp, met : Map[String, Int32]) -> Bool {
  guard self.one is Some(column) else { return false }
  let meets = (what : String) => met[what] = met.get_or_default(what, 0) + 1
  let gone_through = self.states()
  let last = if column == "sum" {
    guard gone_through.summed is Some(last) else {
      if gone_through.given {
        meets("the sum is given another number")
      }
      return false
    }
    let last_ways = []
    for layer in self.layers {
      for does in layer {
        if does is Sums(from) && !(from is (OfNothing | OfAnother)) {
          last_ways.push(from)
        }
      }
    }
    if last_ways is [from] {
      let way = match from {
        OfItself => "itself"
        OfTheCause => "what has caused it"
        _ => "what it was"
      }
      meets("the sum is worked out from \{way}")
    }
    last
  } else {
    let all = gone_through.all.map(s => self.comes_to(column, s))
    let end = all.length() - 1
    guard all[0] != all[end] else {
      if all.iter().any(n => n != all[0]) {
        meets("a total has become another, and is again what it was")
      }
      return false
    }
    let mut last = end
    while all[last - 1] == all[end] {
      last -= 1
    }
    last
  }
  let asked = gone_through.asked.any(a => a.1 == column && a.0 >= last)
  let what = if column == "sum" { "the sum" } else { "a total" }
  let by = if gone_through.erased == Some(last) {
    " by the erasing"
  } else {
    ""
  }
  meets(
    "\{what} has become another\{by}: \{if asked { "asked for" } else { "stops" }}",
  )
  !asked
}

///|
/// Whether it has to stop, by what is left that nobody has looked at again. What has come up is counted in
/// `met`.
fn MadeUp::has_to_stop(self : MadeUp, met : Map[String, Int32]) -> Bool {
  let meets = (what : String) => met[what] = met.get_or_default(what, 0) + 1
  let gone_through = self.states()
  let (states, asked) = (gone_through.all, gone_through.asked)
  let end = states.length() - 1
  let always = (from : Int32, holds : (Map[Int32, Seen]) -> Bool) => {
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
      let last = gone_through.grew.get(n).unwrap_or(-1)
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
      // All that the decision went by and that are there, each as it is now.
      let mut missed = false
      let mut some = false
      let mut at_once = false
      for id, was in states[0] {
        guard self.read.has(Some(was)) && states[end].contains(id) else {
          continue
        }
        let last = gone_through.grew.get(id).unwrap_or(-1)
        if gone_through.looks.any(l => l.0 > last && l.2.contains(id)) {
          some = some || id == n
        } else {
          missed = true
          at_once = at_once ||
            (
              id == n &&
              gone_through.looks.any(l => l.1 > last && l.2.contains(id))
            )
        }
      }
      if looks {
        meets("one of them has grown, and is counted after that")
      } else if !missed {
        meets("one of them has grown, and all are gone through after that")
      } else if some {
        stops = true
        meets(
          "one of them has grown, and is gone through after that, but not all: stops",
        )
      } else if at_once {
        stops = true
        meets(
          "one of them has grown, and is gone through in the same layer: stops",
        )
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
    let and_ = if counted { "counted" } else { "not" }
    if self.there.iter().any(old => old.n == one.n) && n >= 100 {
      meets("one more has the number of one that is gone: \{and_}")
    }
    if gone_through.shared.contains(n) {
      meets("one more that one rule has made and another found: \{and_}")
    }
    if gone_through.by_itself.contains((n, since)) {
      meets("one more has come in by what it has caused itself: \{and_}")
    }
    if gone_through.erased == Some(since) {
      meets("one more has come in by the erasing: \{and_}")
    }
    // It has been in before, and out again.
    let before = Array::makei(since, i => i).filter(i => {
      self.read.has(states[i].get(n))
    })
    if before is [.., was] {
      meets("one more was in once before: \{and_}")
      if gone_through.begins.iter().all(b => !(was + 1 < b && b <= since)) {
        meets("one more was out and in again in one layer: \{and_}")
      }
    }
  }
  for n, _ in states[0] {
    guard !states[end].contains(n) else { continue }
    if self.read.has(states[0].get(n)) {
      meets("one that the decision went by is gone")
    } else if states.iter().any(s => self.read.has(s.get(n))) {
      meets("one had come in, and is gone")
    }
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
    "one of them has grown, and what is asked for says nothing of it: stops", "one of them has grown, and all are gone through after that",
    "one of them has grown, and is gone through after that, but not all: stops",
    "one of them has grown, and is gone through in the same layer: stops",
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
  out.append([
    "one that the decision went by is gone", "one had come in, and is gone",
  ])
  for
    what in [
      "has the number of one that is gone", "that one rule has made and another found",
      "has come in by what it has caused itself", "has come in by the erasing", "was in once before",
      "was out and in again in one layer",
    ] {
    out.push("one more \{what}: counted")
    out.push("one more \{what}: not")
  }
  for
    what in [
      "the sum has become another", "a total has become another", "a total has become another by the erasing",
    ] {
    out.push("\{what}: asked for")
    out.push("\{what}: stops")
  }
  out.append([
    "the sum is given another number", "a total has become another, and is again what it was",
    "the sum is worked out from itself", "the sum is worked out from what has caused it",
    "the sum is worked out from what it was",
  ])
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
  let many = number("AXIOM_RANDOM_MANY", 2000)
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
    let (reads, codes) = one.reads_one(reads, codes)
    let mut how = ""
    @trial.on_sqlite(one.program(reads), codes, async fn(bench) {
      plainly(async fn() {
        bench.seed(
          [
            people[0],
            people[1],
            (
              "Box",
              "b1",
              Map([("sum", Int(0L)), ("note", Int(0L)), ("state", Text("Open"))]),
            ),
            ..one.there.map(t => t.row()),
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
    let by_set = one.has_to_stop(met)
    let by_one = one.one_has_to_stop(met)
    let stops = by_set || by_one
    if stops {
      stopped += 1
    } else {
      through += 1
    }
    let right = match (by_set, by_one) {
      (false, false) => how == "done"
      (false, true) => how.contains("it went by Box")
      (true, false) =>
        how.contains("it went by") && !how.contains("it went by Box")
      (true, true) => how.contains("it went by")
    }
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
  if many >= 2000 {
    assert_eq(have_to_come_up().filter(what => !met.contains(what)), [])
  }
}
