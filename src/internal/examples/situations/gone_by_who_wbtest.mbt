// Whether an order has to be said is told alike when a rule asks whether the row still counts and when it writes out
// what that asks. Of a condition of several parts one that is firm and does not hold is enough, and no part that may
// be changed ever is, whichever of them is written first. Every case is looked at with the two rules written one way
// round and the other.

///|
struct Vat {
  number : @m.Field[Vat, Int64, @m.Mutable]
  read : @m.Field[Vat, Int64, @m.Mutable]
  holds : @m.Field[Vat, Int64, @m.Derived]
  fit : @m.Field[Vat, Int64, @m.Derived]
}

///|
let vat_pen : @m.Pen[Vat] = @m.pen(@m.name("Vat"), c => {
  number: c.mutable("number", @m.int),
  read: c.mutable("read", @m.int),
  holds: c.derived("holds", @m.int),
  fit: c.derived("fit", @m.int),
})

///|
let vat : @m.Entity[Vat] = vat_pen.entity()

///|
struct Keg {
  vat : @m.Field[Keg, @m.Id[Vat], @m.Link]
  k : @m.Field[Keg, Int64, @m.Fixed]
  n : @m.Field[Keg, Int64, @m.Mutable]
  m : @m.Field[Keg, Int64, @m.Mutable]
  ok : @m.Field[Keg, Bool, @m.Mutable]
  st : @m.Field[Keg, St, @m.Staged]
}

///|
let keg_pen : @m.Pen[Keg] = @m.pen(
  @m.name("Keg"),
  c => {
    vat: c.refers("vat_id", vat.name),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
    m: c.mutable("m", @m.int),
    ok: c.mutable("ok", @m.bool),
    st: c.state("st", all=all_st, born=[P, H]),
  },
  keys=c => [@m.key([c.vat.col(), c.k.col()], or_refuse=no)],
)

///|
let keg : @m.Entity[Keg] = keg_pen.entity()

///|
/// One part of what is asked. Only the first may be changed; it is written by nobody here.
#derive(Eq, Debug)
priv enum Part {
  Number
  Key
  State
  /// It is in one of two states, and goes from the one to the other.
  OneOfTwo
  /// A number of the vat it stands in.
  Above
}

///|
/// How it is said.
#derive(Eq, Debug)
priv enum Said {
  InFull
  /// `is_live` of the very row, every part a condition of its own.
  Asked
  /// The same, by way of another who that is the very row.
  AskedTwice
}

///|
/// Where it is said.
#derive(Eq, Debug)
priv enum SaidIn {
  /// In the branch of a rule about a keg that is there. The other rule writes the same cell of it.
  Branch
  /// In the branch of a rule that makes a keg. It writes down how many there are, and the other makes one too.
  NewBranch
  /// In what chooses the kegs that the other goes through. The first makes one.
  Chosen
  /// In a cell of a keg that is made. The other goes through those of which it holds.
  Value
  /// In what a total counts. The first writes the number of a keg, the other reads the total.
  Total
  /// The same, and the first moves the keg from one state to another.
  TotalMoved
  /// In the branch of a rule that makes a keg. The other writes the number of another vat.
  OtherVat
}

///|
struct Tap_vat {
  vat : @m.Field[Tap_vat, @m.Id[Vat], @m.Found]
  other : @m.Field[Tap_vat, @m.Id[Vat], @m.Found]
  keg : @m.Field[Tap_vat, @m.Id[Keg], @m.Found]
}

///|
/// What is asked of a keg. `of`: how one part is written where it stands, and `id` the keg.
fn[H, V] asked_of(
  said : Said,
  parts : Array[Part],
  of : (Part) -> @m.Expr[H, V, Bool],
  id : @m.Expr[H, V, @m.Id[Keg]],
) -> @m.Expr[H, V, Bool] {
  let f = keg.f
  let mine = (me : @m.Me[@m.Plain, Keg], part : Part) => {
    match part {
      Number => me[f.n].less(@m.lit(1L))
      Key => me[f.k].less(@m.lit(1L))
      State => me[f.st].among([P])
      OneOfTwo => me[f.st].among([P, H])
      Above => me[f.vat.then(vat.f.number)].less(@m.lit(1L))
    }
  }
  match said {
    InFull =>
      match parts {
        [a, b] => of(a) & of(b)
        _ => of(parts[0])
      }
    Asked =>
      @m.callers("keg", of=keg, live=me => parts.map(p => (mine(me, p), no))).is_live(
        id,
      )
    AskedTwice => {
      let all = @m.callers("keg", of=keg, never_stops="for this example")
      let inner = all.only(
        "inner",
        me => {
          match parts {
            [a, b] => mine(me, a) & mine(me, b)
            _ => mine(me, parts[0])
          }
        },
        or_refuse=no,
      )
      all.only("outer", me => inner.is_live(me.id()), or_refuse=no).is_live(id)
    }
  }
}

///|
/// One keg with what it takes for some of the parts to hold.
priv struct KegCase {
  place : SaidIn
  said : Said
  parts : Array[Part]
  /// Those that hold.
  yes : Array[Part]
  turned : Bool
}

///|
fn KegCase::k(self : KegCase) -> Int64 {
  if self.yes.contains(Key) {
    -1L
  } else {
    5L
  }
}

///|
fn KegCase::n(self : KegCase) -> Int64 {
  if self.yes.contains(Number) {
    0L
  } else {
    3L
  }
}

///|
fn KegCase::st(self : KegCase) -> St {
  if self.yes.contains(State) {
    P
  } else {
    H
  }
}

///|
fn KegCase::modules(self : KegCase) -> Array[@m.Module] {
  let f = keg.f
  let tap : @m.Interaction[Tap_vat, Unit, @m.System] = @m.interaction(
    "TapVat",
    who=@m.system,
    outcome=@m.done(),
    i => {
      let why = "for this example"
      {
        vat: i.arg_row("vat", vat.name, missing=no, on_its_own=why),
        other: i.arg_row("other", vat.name, missing=no, on_its_own=why),
        keg: i.arg_row("keg", keg.name, missing=no, on_its_own=why),
      }
    },
  )
  [
    @m.module_("kegs", [vat.part(), keg.part(), tap.part()], wires=w => {
      w.when_asked(tap, (i, _) => {
        let skip = @m.skip(why="it is another")
        let make = (k : Int64, e : @m.Event[Keg, Tap_vat]) => {
          keg_pen.or_born([f.vat.matches(e[i.vat]), f.k.matches(@m.lit(k))], [
            f.n.from(e[i.vat.then(vat.f.number)]),
            f.m.from(@m.lit(0L)),
            f.ok.from(@m.lit(false)),
            f.st.born(self.st()),
          ])
        }
        let holds = (x : @m.Host[Keg, Tap_vat]) => {
          asked_of(
            self.said,
            self.parts,
            part => {
              match part {
                Number => x[f.n].less(@m.lit(1L))
                Key => x[f.k].less(@m.lit(1L))
                State => x[f.st].among([P])
                OneOfTwo => x[f.st].among([P, H])
                Above => x[f.vat.then(vat.f.number)].less(@m.lit(1L))
              }
            },
            x.id(),
          )
        }
        let through = (
          where_ : (@m.Raw[Keg, Tap_vat]) -> @m.Expr[Keg, Tap_vat, Bool],
        ) => {
          @m.each(
            keg,
            within=f.vat,
            of=e => e[i.vat],
            where_=(x, _) => where_(x),
            through=keg_pen.rows_in_turn(by=[f.k.rising()]),
            rows=@m.WithNew,
            (x, _) => @m.always(keg_pen.apply(x.set(f.m, @m.lit(1L)))),
          )
        }
        let rules = match self.place {
          Branch =>
            [
              @m.at(keg, e => @m.by_id(e[i.keg]), (x, _) => {
                @m.when(holds(x), keg_pen.apply(x.set(f.m, @m.lit(1L)))).otherwise(
                  skip,
                )
              }),
              @m.at(keg, e => @m.by_id(e[i.keg]), (x, _) => {
                @m.always(keg_pen.apply(x.set(f.m, @m.lit(2L))))
              }),
            ]
          NewBranch =>
            [
              @m.at(keg, e => make(self.k(), e), (x, _) => {
                @m.when(
                  holds(x),
                  keg_pen.apply(x.set(f.m, x[f.vat.then(vat.f.holds)])),
                ).otherwise(skip)
              }),
              @m.at(keg, e => make(7L, e), (x, _) => {
                @m.always(keg_pen.apply(x.set(f.ok, @m.lit(false))))
              }),
            ]
          Chosen =>
            [
              @m.at(keg, e => make(self.k(), e), (x, _) => {
                @m.always(keg_pen.apply(x.set(f.ok, @m.lit(false))))
              }),
              through(x => {
                asked_of(
                  self.said,
                  self.parts,
                  part => {
                    match part {
                      Number => x[f.n].less(@m.lit(1L))
                      Key => x[f.k].less(@m.lit(1L))
                      State => x[f.st].among([P])
                      OneOfTwo => x[f.st].among([P, H])
                      // The types do not let another row in here.
                      Above => @m.lit(false)
                    }
                  },
                  x.id(),
                )
              }),
            ]
          Value =>
            [
              @m.at(keg, e => make(self.k(), e), (x, _) => {
                @m.always(keg_pen.apply(x.set(f.ok, holds(x))))
              }),
              through(x => x[f.ok]),
            ]
          OtherVat =>
            [
              @m.at(keg, e => make(self.k(), e), (x, _) => {
                @m.when(holds(x), keg_pen.apply(x.set(f.m, @m.lit(1L)))).otherwise(
                  skip,
                )
              }),
              @m.at(vat, e => @m.by_id(e[i.other]), (x, _) => {
                @m.always(vat_pen.apply(x.set(vat.f.number, @m.lit(8L))))
              }),
            ]
          Total | TotalMoved =>
            [
              @m.at(keg, e => @m.by_id(e[i.keg]), (x, _) => {
                @m.always(
                  keg_pen.apply(
                    if self.place is Total {
                      x.set(f.n, @m.lit(2L))
                    } else {
                      x.moves(f.st, from=[P], to=H, or_refuse=no)
                    },
                  ),
                )
              }),
              @m.at(vat, e => @m.by_id(e[i.vat]), (x, _) => {
                @m.always(vat_pen.apply(x.set(vat.f.read, x[vat.f.fit])))
              }),
            ]
        }
        if self.turned {
          [rules[1], rules[0]]
        } else {
          rules
        }
      })
      w.compute(vat.f.holds, @m.count(keg, by=f.vat))
      w.compute(
        vat.f.fit,
        if self.place is (Total | TotalMoved) {
          @m.count(keg, by=f.vat, where_=x => {
            asked_of(
              self.said,
              self.parts,
              part => {
                match part {
                  Number => x[f.n].less(@m.lit(1L))
                  Key => x[f.k].less(@m.lit(1L))
                  State => x[f.st].among([P])
                  OneOfTwo => x[f.st].among([P, H])
                  // The types do not let another row in here.
                  Above => @m.lit(false)
                }
              },
              x.id(),
            )
          })
        } else {
          @m.count(keg, by=f.vat)
        },
      )
    }),
  ]
}

///|
/// What comes of it, and what is held and noted on the way.
async fn KegCase::comes_to(self : KegCase, store : @app.Store) -> String {
  let trial = opened(self.modules(), store)
  let at = trial.seed(vat, [
    @trial.holds(vat.f.number, self.n()),
    @trial.holds(vat.f.read, 0L),
  ])
  let other = trial.seed(vat, [
    @trial.holds(vat.f.number, 0L),
    @trial.holds(vat.f.read, 0L),
  ])
  // Of a rule that makes its keg the one that is there is another, of which nothing holds.
  let there = self.place is (Branch | Total | TotalMoved)
  let one = trial.seed(keg, [
    @trial.holds(keg.f.vat, at),
    @trial.holds(keg.f.k, if there { self.k() } else { 9L }),
    @trial.holds(keg.f.n, if there { self.n() } else { 3L }),
    @trial.holds(keg.f.m, 0L),
    @trial.holds(keg.f.ok, false),
    @trial.holds(keg.f.st, if there { self.st() } else { H }),
  ])
  let cap = trial.under().env.cap
  let got = outcome(
    trial,
    () => {
      ignore(
        @engine.dispatch(
          trial.under(),
          Asked(
            interaction="TapVat",
            by={
              kind: System,
              name: "system",
              id: "the clerk",
              claims: [],
              layers: [],
              until: None,
            },
            cells={
              "vat": Text(at.text(cap)),
              "other": Text(other.text(cap)),
              "keg": Text(one.text(cap)),
            },
            seen={},
          ),
        ),
      )
    },
    () => {
      found(
        trial,
        "SELECT \"k\", \"n\", \"m\", \"ok\" FROM \{@names.table("Keg")} ORDER BY 1",
      )
    },
  )
  let late = held_late(trial)
  let notes = trial.layer_notes().length()
  trial.close()
  "\{got}\{late}; \{notes} noted"
}

///|
async test "whether an order has to be said is told alike of whether the row counts and of what that asks" {
  let wrong = []
  let mut met = 0
  let mut alone = 0
  for place in ([Branch, NewBranch, Chosen, Value, Total] : Array[SaidIn]) {
    let all : Array[Array[Part]] = [
      [Number],
      [Key],
      [State],
      [State, Number],
      [Number, State],
      [Key, Number],
      [State, Key],
    ]
    for parts in all {
      // Of a total that does not go by the number the first rule changes nothing.
      let quiet = place is Total && !parts.contains(Number)
      let mut ways : Array[Array[Part]] = [[]]
      for part in parts {
        ways = [..ways, ..ways.map(way => [..way, part])]
      }
      for yes in ways {
        for turned in [false, true] {
          let case = { place, said: InFull, parts, yes, turned, }
          let at = "\{@debug.to_string(place)}, \{@debug.to_string(parts)} of which \{@debug.to_string(yes)}, turned \{turned}"
          let its = case.comes_to(@app.sqlite(":memory:"))
          // A part that is firm and does not hold tells it, and nothing else does. What is written down is firm
          // only if all of it is. Reading a total that another changes needs no order, but it is noted.
          let told = quiet ||
            (
              parts.iter().any(p => p != Number && !yes.contains(p)) &&
              !(place is Value && parts.contains(Number))
            )
          let is_told = if place is Total {
            its.has_suffix("; 2 noted")
          } else {
            !its.has_prefix("needs an order")
          }
          if told != is_told || its.contains("BROKEN") {
            wrong.push("\n\{at}: written out: \{its}")
          }
          if told {
            alone += 1
          } else {
            met += 1
          }
          for said in ([Asked, AskedTwice] : Array[Said]) {
            let case = { ..case, said, }
            let looks = async fn(kind : String, store : @app.Store) {
              let mine = case.comes_to(store)
              if mine != its {
                wrong.push(
                  "\n\{at}, \{kind}: \{@debug.to_string(said)}: \{mine} | written out: \{its}",
                )
              }
            }
            looks("SQLite", @app.sqlite(":memory:"))
            // It is told before anything is written, so that on the other database a part of them is enough.
            if said is Asked && !turned {
              @bench.on_postgres("gone_by_who", async fn(url) {
                looks("PostgreSQL", @app.postgres(url))
              })
            }
          }
        }
      }
    }
  }
  assert_eq(wrong.join(""), "")
  assert_eq((alone, met), (104, 116))
}

///|
/// Where one part of what a total asks goes by what is written, and comes to the same before and after, the total
/// is let be, whatever the other parts are.
async test "a total is let be alike where the part of it that is written about comes to the same" {
  for
    parts in (
      [[OneOfTwo], [OneOfTwo, Number], [Number, OneOfTwo], [State]] :
      Array[Array[Part]]) {
    for number in ([[], [Number]] : Array[Array[Part]]) {
      let yes = [Part::State, ..number]
      let case = { place: TotalMoved, said: InFull, parts, yes, turned: false, }
      let at = "\{@debug.to_string(parts)}, \{@debug.to_string(number)}"
      let its = case.comes_to(@app.sqlite(":memory:"))
      assert_eq(
        its,
        "5 \{case.n()} 0 0; \{if parts is [State] { 3 } else { 2 }} noted",
        msg=at,
      )
      for said in ([Asked, AskedTwice] : Array[Said]) {
        let case = { ..case, said, }
        on_both_kinds((kind, store) => {
          assert_eq(case.comes_to(store), its, msg="\{at}, \{kind}")
        })
      }
    }
  }
}

///|
/// What another vat holds is nothing to a keg that is made in this one.
async test "a row above is asked for alike of a row that is made" {
  for number in ([[], [Number]] : Array[Array[Part]]) {
    let case = {
      place: OtherVat,
      said: InFull,
      parts: [Above],
      yes: number,
      turned: false,
    }
    let its = case.comes_to(@app.sqlite(":memory:"))
    assert_eq(
      its,
      "5 \{case.n()} \{if number is [] { 0 } else { 1 }} 0, 9 3 0 0; 2 noted",
    )
    for said in ([Asked, AskedTwice] : Array[Said]) {
      let case = { ..case, said, }
      on_both_kinds((kind, store) => {
        assert_eq(case.comes_to(store), its, msg=kind)
      })
    }
  }
}

///|
async fn on_both_kinds(run : async (String, @app.Store) -> Unit) -> Unit {
  run("SQLite", @app.sqlite(":memory:"))
  @bench.on_postgres("gone_by_who", async fn(url) {
    run("PostgreSQL", @app.postgres(url))
  })
}
