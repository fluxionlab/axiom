// Which row a rule is about may hang on what another rule of the same dispatch writes. Then it cannot always
// be told at the start, and the row is held only when its turn has come. Meanwhile somebody else may have
// changed it, in a transaction of his own on another connection: then all is done once more from the start, by
// what there is now.

///|
#derive(Eq)
priv enum Chit_state {
  Lies
  Called
}

///|
impl @m.Choice for Chit_state with fn text(self) {
  match self {
    Lies => "lies"
    Called => "called"
  }
}

///|
impl @m.State for Chit_state with fn next(self) {
  match self {
    Lies => [Called]
    Called => []
  }
}

///|
/// `n`: the number of the one that is told when this one is called.
struct Chit {
  k : @m.Field[Chit, Int64, @m.Mutable]
  n : @m.Field[Chit, Int64, @m.Mutable]
  got : @m.Field[Chit, Int64, @m.Mutable]
  st : @m.Field[Chit, Chit_state, @m.Staged]
}

///|
let number_taken : @m.Refusal = @m.refusal("number_taken")

///|
let chit_pen : @m.Pen[Chit] = @m.pen(
  @m.name("Chit"),
  c => {
    k: c.mutable("k", @m.int),
    n: c.mutable("n", @m.int),
    got: c.mutable("got", @m.int),
    st: c.state("st", all=[Lies, Called], born=[Lies]),
  },
  keys=c => [@m.key([c.k.col()], or_refuse=number_taken)],
)

///|
let chit : @m.Entity[Chit] = chit_pen.entity()

///|
struct OnChits {
  one : @m.Field[OnChits, @m.Id[Chit], @m.Told]
  other : @m.Field[OnChits, @m.Id[Chit], @m.Told]
}

///|
fn on_chits(name : String) -> @m.Interaction[OnChits, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    one: i.arg_id("one_id", chit.name, @m.anyones()),
    other: i.arg_id("other_id", chit.name, @m.anyones()),
  })
}

///|
/// It is done to the one, or the other, that the call names, if it is there.
fn to_named(
  which : @m.Field[OnChits, @m.Id[Chit], @m.Told],
  does : (@m.Host[Chit, OnChits]) -> @m.Effect[Chit, OnChits],
  place? : Int32,
) -> @m.Step[OnChits] {
  @m.at(chit, e => @m.by_id(e[which], missing=@m.skip(why="it is gone")), (x, _) => {
    let cases = @m.always(chit_pen.apply(does(x)))
    match place {
      Some(place) => chit_pen.in_turn(cases, place~)
      None => cases
    }
  })
}

///|
/// It is called, and is to tell number 3. What it had before is 0, and nobody has that number.
let calls_it : @m.Interaction[OnChits, Unit, @m.System] = on_chits("CallsIt")

///|
fn calls_it_rules(
  i : OnChits,
  _ : @m.Me[OnChits, @m.System],
) -> Array[@m.Step[OnChits]] {
  [
    to_named(i.one, x => x.set(chit.f.n, @m.lit(3L))),
    to_named(i.one, x => {
      x.moves(chit.f.st, from=[Lies], to=Called, or_refuse=number_taken)
    }),
  ]
}

///|
let gets_ten : @m.Interaction[OnChits, Unit, @m.System] = on_chits("GetsTen")

///|
fn gets_ten_rules(
  i : OnChits,
  _ : @m.Me[OnChits, @m.System],
) -> Array[@m.Step[OnChits]] {
  [to_named(i.other, x => x.set(chit.f.got, x[chit.f.got] + @m.lit(10L)))]
}

///|
let is_removed : @m.Interaction[OnChits, Unit, @m.System] = on_chits(
  "IsRemoved",
)

///|
fn is_removed_rules(
  i : OnChits,
  _ : @m.Me[OnChits, @m.System],
) -> Array[@m.Step[OnChits]] {
  [to_named(i.other, x => x.remove())]
}

///|
let becomes_nine : @m.Interaction[OnChits, Unit, @m.System] = on_chits(
  "BecomesNine",
)

///|
fn becomes_nine_rules(
  i : OnChits,
  _ : @m.Me[OnChits, @m.System],
) -> Array[@m.Step[OnChits]] {
  [to_named(i.other, x => x.set(chit.f.k, @m.lit(9L)))]
}

///|
/// The one takes the number that the other gives up.
let handed_on : @m.Interaction[OnChits, Unit, @m.System] = on_chits("HandedOn")

///|
fn handed_on_rules(
  i : OnChits,
  _ : @m.Me[OnChits, @m.System],
) -> Array[@m.Step[OnChits]] {
  [
    to_named(i.other, x => x.set(chit.f.k, @m.lit(9L)), place=0),
    to_named(i.one, x => x.set(chit.f.k, @m.lit(3L)), place=1),
  ]
}

///|
/// Both get ten: the one first, or the other.
let both_get_ten : @m.Interaction[OnChits, Unit, @m.System] = on_chits(
  "BothGetTen",
)

///|
let both_get_ten_the_other_first : @m.Interaction[OnChits, Unit, @m.System] = on_chits(
  "BothGetTenTheOtherFirst",
)

///|
fn both_get_ten_rules(i : OnChits, one_first : Bool) -> Array[@m.Step[OnChits]] {
  let gets_ten = (which, place : Int32) => {
    to_named(which, x => x.set(chit.f.got, x[chit.f.got] + @m.lit(10L)), place~)
  }
  if one_first {
    [gets_ten(i.one, 0), gets_ten(i.other, 1)]
  } else {
    [gets_ten(i.one, 1), gets_ten(i.other, 0)]
  }
}

///|
let chits_ : @m.Module = @m.module_(
  "chits",
  [
    chit.part(),
    calls_it.part(),
    gets_ten.part(),
    is_removed.part(),
    becomes_nine.part(),
    handed_on.part(),
    both_get_ten.part(),
    both_get_ten_the_other_first.part(),
  ],
  wires=w => {
    w.when_asked(calls_it, calls_it_rules)
    w.when_asked(gets_ten, gets_ten_rules)
    w.when_asked(is_removed, is_removed_rules)
    w.when_asked(becomes_nine, becomes_nine_rules)
    w.when_asked(handed_on, handed_on_rules)
    w.when_asked(both_get_ten, (i, _) => both_get_ten_rules(i, true))
    w.when_asked(both_get_ten_the_other_first, (i, _) => {
      both_get_ten_rules(i, false)
    })
    w.on(chit.f.st.enters(Called), [
      @m.at(
        chit,
        e => {
          @m.by_key(
            [chit.f.k.matches(e[chit.f.n])],
            missing=@m.skip(why="nobody has it"),
          )
        },
        (x, _) => {
          @m.always(
            chit_pen.apply(x.set(chit.f.got, x[chit.f.got] + @m.lit(100L))),
          )
        },
      ),
    ])
  },
)

///|
/// The two are `one`, which is called, and the other, which has number 3. `one_first`: whether it comes
/// first in the order in which rows are held. What is found late is waited for where it comes after all
/// that is held, and else it is tried once and all begins again.
async fn two_chits(
  t : @trial.Trial,
  one_first : Bool,
) -> (@m.Id[Chit], @m.Id[Chit]) {
  let cap = t.under().env.cap
  let made = async fn(k) {
    t.seed(chit, [
      @trial.holds(chit.f.k, k),
      @trial.holds(chit.f.n, 0L),
      @trial.holds(chit.f.got, 0L),
      @trial.holds(chit.f.st, Lies),
    ])
  }
  for ;; {
    let (one, other) = (made(1L), made(3L))
    if (one.text() < other.text()) == one_first {
      return (one, other)
    }
    no_chits(t)
  }
}

///|
fn cause_of(
  t : @trial.Trial,
  what : @m.Interaction[OnChits, Unit, @m.System],
  one : @m.Id[Chit],
  other : @m.Id[Chit],
) -> @run.Cause {
  let cap = t.under().env.cap
  Asked(
    interaction=what.name,
    by={
      kind: System,
      name: "system",
      id: "the clerk",
      claims: [],
      layers: [],
      until: None,
    },
    cells={ "one_id": Text(one.text()), "other_id": Text(other.text()) },
    seen={},
  )
}

///|
async fn chits_now(t : @trial.Trial) -> String {
  let f = chit.f
  let all = t
    .rows(chit)
    .map(x => (x[f.k], x[f.n], x[f.got], @m.Choice::text(x[f.st])))
  all.sort()
  all.map(x => "\{x.0} \{x.1} \{x.2} \{x.3}").join(", ")
}

///|
async fn no_chits(t : @trial.Trial) -> Unit {
  let by = t.door().system("the clerk")
  for x in t.rows(chit) {
    ignore(
      t
      .app()
      .dispatch(is_removed, by~, [
        is_removed.f.one.to(x.id()),
        is_removed.f.other.to(x.id()),
      ]),
    )
  }
}

///|
async fn on_chits_twice(
  name : String,
  f : async (@trial.Trial, Bool) -> Unit,
) -> Unit {
  for one_first in [true, false] {
    @bench.on_postgres("held_late_\{name}_\{one_first}", async fn(url) {
      let t = @trial.Trial::open(
        [chits_],
        store=@app.postgres(url),
        starts_at=start,
      )
      // Whoever waits for the other for ever is told so.
      @async.with_timeout(60_000, () => f(t, one_first)) catch {
        error =>
          fail(
            "\{name}, \{if one_first { "the one that is called" } else { "the other" }} first: \{told_of(error)}",
          )
      }
      t.close()
    })
  }
}

///|
/// What another does to the row that has number 3 while it is not held yet, and what there has to be
/// afterwards: as if the other had come first.
let meanwhile : Array[(@m.Interaction[OnChits, Unit, @m.System], String)] = [
  (gets_ten, "1 3 0 called, 3 0 110 lies"),
  (is_removed, "1 3 0 called"),
  (becomes_nine, "1 3 0 called, 9 0 0 lies"),
]

///|
/// It has all that could be told at the start, has read what it has found since, and is about to hold the
/// first of that: the number, or the row.
fn holds_more() -> (@run.Point) -> Bool {
  let mut all = false
  let mut met = false
  point => {
    if point is Held {
      all = true
    }
    if all && !met && point is (BeforeKey(_, _) | BeforeRow(_, _, _)) {
      met = true
      true
    } else {
      false
    }
  }
}

///|
async test "a row that is found late has been changed meanwhile, and all is done by what there is now" {
  on_chits_twice("changed", async fn(t, one_first) {
    for case in meanwhile {
      let (what, expect) = case
      let (one, other) = two_chits(t, one_first)
      let stops = @bench.Stops::new(holds_more())
      @async.with_task_group(async fn(group) {
        let first = group.spawn(() => {
          @engine.dispatch(
            t.under().probed(stops.probe()),
            cause_of(t, calls_it, one, other),
          )
        })
        ignore(stops.reached())
        ignore(@engine.dispatch(t.under(), cause_of(t, what, one, other)))
        stops.let_go()
        ignore(first.wait())
      })
      let again = stops.seen().filter(p => p is Again(_)).length()
      assert_eq((what.name, chits_now(t), again), (what.name, expect, 1))
      no_chits(t)
    }
  })
}

///|
async test "a row that is found late is held by another who has changed it and not committed yet" {
  on_chits_twice("waited_for", async fn(t, one_first) {
    for case in meanwhile {
      let (what, expect) = case
      let (one, other) = two_chits(t, one_first)
      let stops = @bench.Stops::new(p => p is BeforeCommit)
      @async.with_task_group(async fn(group) {
        let changing = group.spawn(() => {
          @engine.dispatch(
            t.under().probed(stops.probe()),
            cause_of(t, what, one, other),
          )
        })
        ignore(stops.reached())
        let mut done = false
        let calling = group.spawn(async fn() {
          ignore(@engine.dispatch(t.under(), cause_of(t, calls_it, one, other)))
          done = true
        })
        // Time enough to read what there was before, and to stand before the lock.
        @async.sleep(300)
        assert_false(done)
        stops.let_go()
        ignore(changing.wait())
        calling.wait()
      })
      assert_eq((what.name, chits_now(t)), (what.name, expect))
      no_chits(t)
    }
  })
}

///|
/// The one has the first row and comes to want the second; the other wants both, and may have the second.
async test "whoever finds a row late and whoever wants both rows do not wait for each other for ever" {
  // Whichever is first: what is handed on is told a hundred before it, or after it.
  let both : Array[(@m.Interaction[OnChits, Unit, @m.System], Array[String])] = [
    (both_get_ten, ["1 3 10 called, 3 0 110 lies"]),
    (both_get_ten_the_other_first, ["1 3 10 called, 3 0 110 lies"]),
    (handed_on, ["3 3 100 called, 9 0 0 lies", "3 3 0 called, 9 0 100 lies"]),
  ]
  on_chits_twice("both", async fn(t, one_first) {
    for case in both {
      let (what, expect) = case
      for round in 0..<12 {
        let (one, other) = two_chits(t, one_first)
        // The first two are led to meet; the others meet as it happens.
        let stops = @bench.Stops::new(
          if round < 2 {
            holds_more()
          } else {
            _ => false
          },
        )
        @async.with_task_group(async fn(group) {
          let first = group.spawn(() => {
            @engine.dispatch(
              t.under().probed(stops.probe()),
              cause_of(t, calls_it, one, other),
            )
          })
          if round < 2 {
            ignore(stops.reached())
          }
          let second = group.spawn(() => {
            @engine.dispatch(t.under(), cause_of(t, what, one, other))
          })
          if round < 2 {
            // Time enough for it to have what it can get, and to wait for the rest.
            @async.sleep(200)
            stops.let_go()
          }
          ignore(first.wait())
          ignore(second.wait())
        })
        let now = chits_now(t)
        guard expect.contains(now) else {
          fail(
            "\{what.name}, round \{round}: it is \{now}, and has to be one of \{expect.join(" / ")}",
          )
        }
        no_chits(t)
      }
    }
  })
}
