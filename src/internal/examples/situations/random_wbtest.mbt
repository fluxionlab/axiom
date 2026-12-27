// What the checks with random rules have in common. Each seed makes rules of its own; what they come
// to is worked out by hand, in every order that is not said against, and compared with what the
// engine has done. Without parameters each check does a few, always the same ones.
//
// `AXIOM_RANDOM_MANY`: how many seeds each check does. `AXIOM_RANDOM_FIRST`: the first of them.
// `AXIOM_RANDOM_ON=pg`: on PostgreSQL. Where any of them is given, what came of them is printed too.

///|
/// The same numbers for the same seed, wherever it is run. Seeds that follow each other have nothing to do with
/// each other (SplitMix64: `at` goes on by one constant, and every number is mixed out of it).
struct Dice {
  mut at : UInt64
}

///|
fn mixed(n : UInt64) -> UInt64 {
  let n = (n ^ (n >> 30)) * 0xBF58476D1CE4E5B9UL
  let n = (n ^ (n >> 27)) * 0x94D049BB133111EBUL
  n ^ (n >> 31)
}

///|
fn Dice::new(seed : Int32, apart : UInt64) -> Dice {
  { at: mixed(mixed(seed.to_uint64()) + apart), }
}

///|
/// One of the first `n` numbers, from 0 on.
fn Dice::roll(self : Dice, n : Int32) -> Int32 {
  self.at = self.at + 0x9E3779B97F4A7C15UL
  (mixed(self.at) % n.to_uint64()).to_int()
}

///|
priv struct Tries {
  name : String
  first : Int32
  many : Int32
  on_pg : Bool
  /// How many were opened with nothing said of who is first.
  mut released : Int32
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
    released: 0,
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
async fn Tries::on(self : Tries, run : async (@app.Store) -> String) -> String {
  guard self.on_pg else { return run(@app.sqlite(":memory:")) }
  let mut out = ""
  @bench.on_postgres("random", async fn(url) { out = run(@app.postgres(url)) })
  out
}

///|
/// Opens what a seed has made up. Where the application is refused, the check says for what: all that the rules
/// are made up of can be declared, and a seed that is not opened has compared nothing.
async fn opened(modules : Array[@m.Module], store : @app.Store) -> @trial.Trial {
  opened_unsaid(modules, store) catch {
    @app.Rejected(found) =>
      fail("not opened: \{found.map(f => "\{f}").join("; ")}")
  }
}

///|
/// It stopped, for this reason or for that, and nothing of it was written.
fn nothing_done(end : String) -> Bool {
  end is ("refused" | "made and removed" | "read of a row that is gone")
}

///|
/// Compares one seed. `got`: what the engine came to. `hand`: what the orders come to that are not said against.
/// Whether an order has to be said is not worked out here once more: where none is asked for, all the orders have to
/// come to the same, and to what the engine came to; and where one is, `with_all_said` tells what the engine and the
/// orders come to once every rule says where it stands. `listed_turned`: what the engine comes to with the rules listed the
/// other way round; where nothing is said and nothing is asked for, that is another order of theirs. Says what became of it.
async fn Tries::compare(
  self : Tries,
  got : String,
  hand : Array[String],
  said~ : Bool,
  with_all_said~ : async () -> (String, Array[String]),
  listed_turned~ : async () -> String,
  show : String,
) -> String {
  let what = self.compared(
    got,
    hand,
    said~,
    if said {
      "all said"
    } else {
      "free"
    },
    show,
  )
  if what == "free: needs an order" {
    let (got, hand) = with_all_said()
    ignore(self.compared(got, hand, said=true, "said after all", show))
  } else if !said {
    self.released += 1
    let turned = listed_turned()
    self.note("free: once more with the rules listed the other way round")
    if turned != got {
      self.differs(
        "\{show}\n  free, and listed the other way round it comes to something else\n  got     \{got}\n  turned  \{turned}",
      )
    }
  }
  what
}

///|
fn Tries::compared(
  self : Tries,
  got : String,
  hand : Array[String],
  said~ : Bool,
  kind : String,
  show : String,
) -> String {
  let at_start = got.has_suffix(ONLY_AT_THE_START)
  let got = of_the_dispatch(got)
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
      "\{show}\n  \{kind}: \{why}\n  got     \{got}\n  by hand \{@debug.to_string(hand)}",
    )
  }
  if at_start {
    if said {
      tell("the start asks for an order though all is said")
    } else {
      self.note("the start asks for an order, and this dispatch does not")
    }
  }
  match end {
    "broken" => tell("the engine has stopped by itself")
    "needs an order" => {
      if said {
        tell("an order is asked for though all is said")
      }
      if hand.length() == 1 {
        self.note("needs an order, though all come to the same this time")
      }
    }
    _ =>
      if hand.length() > 1 && nothing_done(got) && hand.iter().all(nothing_done) {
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
  "\{kind}: \{end}"
}

///|
/// The seeds, one after the other. Each is counted when it has been gone through and the next is asked for, so
/// that a check that stops on the way cannot be taken for one that has found nothing. As an order is asked for wherever
/// two have to do with one column, most seeds that say none are not opened: there are more seeds until one in four of
/// them has been, or there are five times as many.
fn Tries::seeds(self : Tries) -> Iter[Int32] {
  let mut seed = self.first
  Iter(() => {
    if seed > self.first {
      self.note(
        if seed <= self.first + self.many {
          "seeds gone through"
        } else {
          "more seeds, for those that are opened with nothing said"
        },
      )
    }
    guard seed < self.first + self.many ||
      (self.released < self.many / 4 && seed < self.first + self.many * 5) else {
      return None
    }
    seed += 1
    Some(seed - 1)
  })
}

///|
/// `has_to`: what has to have come about at least once, so that the check has compared anything.
fn Tries::ends(self : Tries, has_to : Array[String]) -> Unit raise {
  if self.told {
    for what, n in self.tally {
      println("TALLY \{self.name} \{what} = \{n}")
    }
  }
  let through = self.tally.get("seeds gone through").unwrap_or(0)
  guard through == self.many else {
    fail("\{self.name}: of \{self.many} seeds \{through} were gone through")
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
