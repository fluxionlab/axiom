// What the checks with random rules have in common. Each seed makes rules of its own; what they come
// to is worked out by hand, in every order that is not said against, and compared with what the
// engine has done. Without parameters each check does a few, always the same ones.
//
// `AXIOM_RANDOM_MANY`: how many seeds each check does. `AXIOM_RANDOM_FIRST`: the first of them.
// `AXIOM_RANDOM_ON=pg`: on PostgreSQL. Where any of them is given, what came of them is printed too.

///|
/// The same numbers for the same seed, wherever it is run.
struct Dice {
  mut at : UInt64
}

///|
fn Dice::new(seed : Int32, apart : UInt64) -> Dice {
  let dice : Dice = { at: seed.to_uint64() * 104729UL + apart, }
  for _ in 0..<5 {
    ignore(dice.roll(7))
  }
  dice
}

///|
fn Dice::roll(self : Dice, n : Int32) -> Int32 {
  self.at = self.at * 6364136223846793005UL + 1442695040888963407UL
  ((self.at >> 33) % n.to_uint64()).to_int()
}

///|
priv struct Tries {
  name : String
  first : Int32
  many : Int32
  on_pg : Bool
  /// Whether one of the parameters is given.
  told : Bool
  tally : Map[String, Int32]
  wrong : Array[String]
}

///|
fn Tries::new(name : String) -> Tries raise {
  let number = (name : String, otherwise : Int32) => {
    match @env.get_env_var(name) {
      Some(text) => (@string.parse_int(text), true)
      None => (otherwise, false)
    }
  }
  let (first, a) = number("AXIOM_RANDOM_FIRST", 1)
  let (many, b) = number("AXIOM_RANDOM_MANY", 60)
  let on_pg = @env.get_env_var("AXIOM_RANDOM_ON") is Some("pg")
  {
    name,
    first,
    many,
    on_pg,
    told: a || b || on_pg,
    tally: Map([]),
    wrong: [],
  }
}

///|
fn Tries::note(self : Tries, what : String) -> Unit {
  self.tally[what] = self.tally.get(what).unwrap_or(0) + 1
}

///|
/// This seed came to something else than it has to.
fn Tries::differs(self : Tries, what : String) -> Unit {
  self.wrong.push(what)
  if self.told {
    println("WRONG \{self.name} \{what}")
  }
}

///|
async fn Tries::on(
  self : Tries,
  run : async (@app.Store) -> (String, Bool),
) -> (String, Bool) {
  guard self.on_pg else { return run(@app.sqlite(":memory:")) }
  let mut out = ("", false)
  @bench.on_postgres("random", async fn(url) { out = run(@app.postgres(url)) })
  out
}

///|
/// It stopped, for this reason or for that, and nothing of it was written.
fn nothing_done(end : String) -> Bool {
  end is ("refused" | "made and removed" | "read of a row that is gone")
}

///|
/// Compares one seed. `got`: what the engine came to, and whether a rule has gone by what was there
/// before another changed it, of which nothing was said. `hand`: what the orders come to that are not
/// said against. `said`: of every rule it is said where it stands. Says what became of it.
fn Tries::compare(
  self : Tries,
  got : (String, Bool),
  hand : Array[String],
  said~ : Bool,
  may_ask~ : Bool = false,
  show : String,
) -> String {
  let (got, old) = got
  let kind = if said { "all said" } else if old { "old read" } else { "free" }
  let end = if got.contains("BROKEN") {
    "broken"
  } else if got == "needs an order" || nothing_done(got) {
    got
  } else {
    "done"
  }
  self.note("\{kind}: \{end}")
  let tell = (why : String) => {
    self.differs(
      "\{show}\n  \{why}\n  got     \{got}\n  by hand \{@debug.to_string(hand)}",
    )
  }
  match end {
    "broken" => tell("the engine has stopped by itself")
    "needs an order" => {
      if said && !may_ask {
        tell("an order is asked for though all is said")
      }
      if hand.length() == 1 {
        self.note("needs an order, though all come to the same this time")
      }
    }
    _ =>
      // Whoever goes by what was there has said so by leaving the order out.
      if !old {
        if hand.length() > 1 &&
          nothing_done(got) &&
          hand.iter().all(nothing_done) {
          // Which of the reasons is told may hang on the row that a set begins with.
          if !hand.contains(got) {
            tell("it stops for another reason than by hand")
          }
        } else if hand.length() != 1 {
          tell("the orders do not come to the same, and none was asked for")
        } else if hand[0] != got {
          tell("it is not what comes of it by hand")
        }
      }
  }
  "\{kind}: \{end}"
}

///|
/// `has_to`: what has to have come about at least once, so that the check has compared anything.
fn Tries::ends(self : Tries, has_to : Array[String]) -> Unit raise {
  if self.told {
    for what, n in self.tally {
      println("TALLY \{self.name} \{what} = \{n}")
    }
  }
  guard self.wrong is [] else {
    fail(
      "\{self.name}: \{self.wrong.length()} of \{self.many} seeds from \{self.first} on are wrong\n\{self.wrong[:if self.wrong.length() < 5 { self.wrong.length() } else { 5 }].to_owned().join("\n")}",
    )
  }
  guard self.many >= 60 else { return }
  for what in has_to {
    guard self.tally.contains(what) else {
      fail("\{self.name}: of \{self.many} seeds none was \{what}")
    }
  }
}

///|
/// Everything that comes of an order in which each comes after those that `late(j, i)` says have to
/// come before it. `does`: what one order comes to.
fn every_order(
  many : Int32,
  before : (Int32, Int32) -> Bool,
  does : (Array[Int32]) -> String,
) -> Array[String] {
  let out : Map[String, Unit] = Map([])
  let line : Array[Int32] = []
  let used = Array::make(many, false)
  fn go() {
    if line.length() == many {
      out[does(line)] = ()
      return
    }
    for i in 0..<many {
      guard !used[i] else { continue }
      let mut late = false
      for j in 0..<many {
        if !used[j] && j != i && before(j, i) {
          late = true
        }
      }
      guard !late else { continue }
      used[i] = true
      line.push(i)
      go()
      ignore(line.pop())
      used[i] = false
    }
  }
  go()
  out.keys().collect()
}
