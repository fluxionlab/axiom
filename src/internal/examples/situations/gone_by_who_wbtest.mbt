// It comes to the same whether a rule asks if the row still counts or writes out what that asks: for which order the start
// asks, and what there is afterwards, whoever is first. Every case is looked at with the two rules written one way round
// and the other.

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
/// One part of what is asked.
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
  /// Whether the first of the two rules is first, if that is said.
  first : Bool?
}

///|
/// Where the first of the two stands, and where the other.
fn KegCase::places(self : KegCase) -> (Int32?, Int32?) {
  match self.first {
    Some(true) => (Some(0), Some(1))
    Some(false) => (Some(1), Some(0))
    None => (None, None)
  }
}

///|
/// What there is afterwards, by hand: number, n, m and whether it is ok of each keg; and what is read of the total.
fn KegCase::by_hand(self : KegCase, first : Bool) -> String {
  // In one of two states it is all the time.
  let holds = (part : Part) => part is OneOfTwo || self.yes.contains(part)
  let all = self.parts.iter().all(holds)
  let bit = (yes : Bool) => if yes { 1 } else { 0 }
  let (k, n) = (self.k(), self.n())
  let another = "9 3 0 0"
  match self.place {
    Branch => "\{k} \{n} \{if !first && all { 1 } else { 2 }} 0 | 0"
    NewBranch => {
      let many = if first { 2 } else { 3 }
      "\{k} \{n} \{if all { many } else { 0 }} 0, 7 \{n} 0 0, \{another} | 0"
    }
    Chosen => "\{k} \{n} \{bit(first && all)} 0, \{another} | 0"
    Value => "\{k} \{n} \{bit(first && all)} \{bit(all)}, \{another} | 0"
    OtherVat => "\{k} \{n} \{bit(all)} 0, \{another} | 0"
    // It is given two, or goes to the other state, and is not one of them any more if that is asked.
    Total =>
      "\{k} 2 0 0 | \{bit(all && !(first && self.parts.contains(Number)))}"
    TotalMoved =>
      "\{k} \{n} 0 0 | \{bit(all && !(first && self.parts.contains(State)))}"
  }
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
  let (one, other) = self.places()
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
            (x, _) => {
              in_its_turn(
                keg_pen,
                other,
                @m.always(keg_pen.apply(x.set(f.m, @m.lit(1L)))),
              )
            },
          )
        }
        let first = (cases : @m.Cases[Keg, Tap_vat]) => {
          in_its_turn(keg_pen, one, cases)
        }
        let if_holds = (
          x : @m.Host[Keg, Tap_vat],
          value : @m.Expr[Keg, Tap_vat, Int64],
        ) => @m.when(holds(x), keg_pen.apply(x.set(f.m, value))).otherwise(skip)
        let rules = match self.place {
          Branch =>
            [
              @m.at(keg, e => @m.by_id(e[i.keg]), (x, _) => {
                first(if_holds(x, @m.lit(1L)))
              }),
              @m.at(keg, e => @m.by_id(e[i.keg]), (x, _) => {
                in_its_turn(
                  keg_pen,
                  other,
                  @m.always(keg_pen.apply(x.set(f.m, @m.lit(2L)))),
                )
              }),
            ]
          NewBranch =>
            [
              @m.at(keg, e => make(self.k(), e), (x, _) => {
                first(if_holds(x, x[f.vat.then(vat.f.holds)]))
              }),
              @m.at(keg, e => make(7L, e), (x, _) => {
                in_its_turn(
                  keg_pen,
                  other,
                  @m.always(keg_pen.apply(x.set(f.ok, @m.lit(false)))),
                )
              }),
            ]
          Chosen =>
            [
              @m.at(keg, e => make(self.k(), e), (x, _) => {
                first(@m.always(keg_pen.apply(x.set(f.ok, @m.lit(false)))))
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
                first(@m.always(keg_pen.apply(x.set(f.ok, holds(x)))))
              }),
              through(x => x[f.ok]),
            ]
          // They meet in what the new one is given of its vat.
          OtherVat =>
            [
              @m.at(keg, e => make(self.k(), e), (x, _) => {
                in_its_turn(vat_pen, one, if_holds(x, @m.lit(1L)))
              }),
              @m.at(vat, e => @m.by_id(e[i.other]), (x, _) => {
                in_its_turn(
                  vat_pen,
                  other,
                  @m.always(vat_pen.apply(x.set(vat.f.number, @m.lit(8L)))),
                )
              }),
            ]
          Total | TotalMoved =>
            [
              @m.at(keg, e => @m.by_id(e[i.keg]), (x, _) => {
                first(
                  @m.always(
                    keg_pen.apply(
                      if self.place is Total {
                        x.set(f.n, @m.lit(2L))
                      } else {
                        x.moves(f.st, from=[P], to=H, or_refuse=no)
                      },
                    ),
                  ),
                )
              }),
              @m.at(vat, e => @m.by_id(e[i.vat]), (x, _) => {
                in_its_turn(
                  keg_pen,
                  other,
                  @m.always(vat_pen.apply(x.set(vat.f.read, x[vat.f.fit]))),
                )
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
/// What comes of it; and in what the two meet, where nothing is said of them.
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
    async fn() {
      let kegs = found(
        trial,
        "SELECT \"k\", \"n\", \"m\", \"ok\" FROM \{@names.table("Keg")} ORDER BY 1",
      )
      let read = found(
        trial,
        "SELECT MAX(\"read\") FROM \{@names.table("Vat")}",
      )
      "\{kegs} | \{read}"
    },
  )
  let late = held_late(trial)
  let asks = what_is_asked(trial)
  trial.close()
  if asks == "" {
    "\{got}\{late}"
  } else {
    "\{got}\{late}: \{asks}"
  }
}

///|
/// Every way of saying it comes to `at` as long as nothing is said of the two, and to what is worked out by hand where one
/// of them is first.
async fn KegCase::is_alike(self : KegCase, at : String) -> Unit {
  let (a, b) = if self.turned { (2, 1) } else { (1, 2) }
  let name = "\{@debug.to_string(self.place)}, \{@debug.to_string(self.parts)} of which \{@debug.to_string(self.yes)}, turned \{self.turned}"
  for first in [None, Some(true), Some(false)] {
    let expect = match first {
      Some(first) => self.by_hand(first)
      None =>
        if at == "" {
          assert_eq(self.by_hand(true), self.by_hand(false))
          self.by_hand(true)
        } else {
          "needs an order: TapVat#\{a} ; TapVat#\{b}: \{at}"
        }
    }
    for said in ([InFull, Asked, AskedTwice] : Array[Said]) {
      // Once is enough for how they are listed, where it is said who is first.
      if self.turned && first is Some(_) && !(said is InFull) {
        continue
      }
      let case = { ..self, said, first, }
      let looks = async fn(kind : String, store : @app.Store) {
        let its = case.comes_to(store)
        // The rules are told in the order they are listed in.
        let its = if self.turned {
          its.replace(old="TapVat#1 ; TapVat#2", new="TapVat#2 ; TapVat#1")
        } else {
          its
        }
        assert_eq(
          its,
          expect,
          msg="\{name}, \{@debug.to_string(first)}, \{@debug.to_string(said)}, \{kind}",
        )
      }
      looks("SQLite", @app.sqlite(":memory:"))
      // On the other database a part of them is enough.
      if said is Asked && !self.turned && first is Some(true) {
        @bench.on_postgres("gone_by_who", async fn(url) {
          looks("PostgreSQL", @app.postgres(url))
        })
      }
    }
  }
}

///|
async test "it comes to the same whether it is asked if the row counts or what that asks is written out" {
  let mut many = 0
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
      let at = match place {
        Branch => "Keg.m"
        NewBranch => "which Keg there are, Vat.holds"
        Chosen => "which Keg there are"
        Value => "which Keg there are, Keg.ok"
        // Of a total that does not go by the number the first rule changes nothing.
        _ => if parts.contains(Number) { "Vat.fit" } else { "" }
      }
      let mut ways : Array[Array[Part]] = [[]]
      for part in parts {
        ways = [..ways, ..ways.map(way => [..way, part])]
      }
      for yes in ways {
        for turned in [false, true] {
          let case = { place, said: InFull, parts, yes, turned, first: None, }
          case.is_alike(at)
          many += 1
        }
      }
    }
  }
  assert_eq(many, 220)
}

///|
/// Where one part of what a total asks goes by what is written, and comes to the same before and after, the total stays
/// what it was. It has to be said all the same who is first.
async test "a total that goes by what is written, and may come to the same" {
  for
    parts in (
      [[OneOfTwo], [OneOfTwo, Number], [Number, OneOfTwo], [State]] :
      Array[Array[Part]]) {
    for number in ([[], [Number]] : Array[Array[Part]]) {
      let yes = [Part::State, ..number]
      {
        place: TotalMoved,
        said: InFull,
        parts,
        yes,
        turned: false,
        first: None,
      }.is_alike("Vat.fit")
    }
  }
}

///|
/// What another vat holds is nothing to a keg that is made in this one. That it is another is not told by the columns.
async test "a row above is asked for alike of a row that is made" {
  for number in ([[], [Number]] : Array[Array[Part]]) {
    let yes : Array[Part] = if number is [] { [] } else { [Number, Above] }
    {
      place: OtherVat,
      said: InFull,
      parts: [Above],
      yes,
      turned: false,
      first: None,
    }.is_alike("Vat.number")
  }
}
