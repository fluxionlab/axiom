// A rule makes a row and goes on with it: it changes what the row was born with, all in one turn. Whoever comes after it
// meets what the row is once that turn is over, and not what it was born with. Here a rule makes locker 5 and does one more
// thing to it, and another looks at the lockers of the same room in one of the ways in which a new row can be met. Which is
// first has to be said of any two of these, also where the other never comes to the new one.

///|
#derive(Eq)
priv enum Lock {
  Free
  Taken
}

///|
impl @m.Choice for Lock with fn text(self) {
  match self {
    Free => "free"
    Taken => "taken"
  }
}

///|
impl @m.State for Lock with fn next(self) {
  match self {
    Free => [Taken]
    Taken => []
  }
}

///|
struct LockerRoom {
  taken : @m.Field[LockerRoom, Int64, @m.Derived]
}

///|
let locker_room_pen : @m.Pen[LockerRoom] = @m.pen(@m.name("LockerRoom"), c => {
  taken: c.derived("taken", @m.int),
})

///|
let locker_room : @m.Entity[LockerRoom] = locker_room_pen.entity()

///|
struct Locker {
  room : @m.Field[Locker, @m.Id[LockerRoom], @m.Link]
  k : @m.Field[Locker, Int64, @m.Mutable]
  n : @m.Field[Locker, Int64, @m.Mutable]
  m : @m.Field[Locker, Int64, @m.Mutable]
  st : @m.Field[Locker, Lock, @m.Staged]
}

///|
let locker_no : @m.Refusal = @m.refusal("locker_no")

///|
let locker_pen : @m.Pen[Locker] = @m.pen(
  @m.name("Locker"),
  c => {
    room: c.refers("room_id", locker_room.name),
    k: c.mutable("k", @m.int),
    n: c.mutable("n", @m.int),
    m: c.mutable("m", @m.int),
    st: c.state("st", all=[Free, Taken], born=[Free]),
  },
  keys=c => [@m.key([c.room.col(), c.k.col()], or_refuse=locker_no)],
)

///|
let locker : @m.Entity[Locker] = locker_pen.entity()

///|
struct HandOut {
  room : @m.Field[HandOut, @m.Id[LockerRoom], @m.Found]
  one : @m.Field[HandOut, @m.Id[Locker], @m.Found]
}

///|
/// What is done to the new locker at once.
#derive(Eq, Debug)
priv enum AtOnce {
  /// It is given what it has.
  TheSame
  GetsNumber7
  GetsOne
  IsTaken
}

///|
/// What the other rule looks for.
#derive(Eq, Debug)
priv enum Looks {
  /// It makes sure that there is a locker 7.
  ForNumber7
  /// It goes through those that have one, told by the set or by the arm.
  WithOne(Bool)
  /// The same of those that are taken.
  ThatAreTaken(Bool)
  /// It takes a locker that was there, and writes down how many are taken.
  ForTheTotal
}

///|
/// Whether it may meet the new row, by hand: whether the locker is, or may come to be, what the other looks for.
fn Looks::meets(self : Looks, at_once : AtOnce) -> Bool {
  match self {
    ForNumber7 => at_once is GetsNumber7
    WithOne(_) => at_once is GetsOne
    ThatAreTaken(_) | ForTheTotal => at_once is IsTaken
  }
}

///|
/// In what the two meet, by hand. Whoever goes through a room goes by the numbers as well, for they tell the turns.
fn Looks::at(self : Looks, at_once : AtOnce) -> String {
  let more = match (at_once, self) {
    (TheSame | GetsOne, WithOne(_)) => ", Locker.n"
    (GetsNumber7, ForNumber7 | WithOne(_) | ThatAreTaken(_)) => ", Locker.k"
    (IsTaken, ThatAreTaken(_)) => ", Locker.st"
    // The total goes by the state, and the other moves that as well.
    (IsTaken, ForTheTotal) => ", LockerRoom.taken, Locker.st"
    (_, ForTheTotal) => ", LockerRoom.taken"
    _ => ""
  }
  "which Locker there are\{more}"
}

///|
/// What there is afterwards, by hand: number, n, m and state of each. `makes_first`: the one that makes the locker
/// is first.
fn Looks::by_hand(self : Looks, at_once : AtOnce, makes_first : Bool) -> String {
  let (k, n, st) = match at_once {
    TheSame => (5, 0, "free")
    GetsNumber7 => (7, 0, "free")
    GetsOne => (5, 1, "free")
    IsTaken => (5, 0, "taken")
  }
  let found = makes_first && self.meets(at_once)
  let made = "\{k} \{n} \{if found && !(self is ForTheTotal) { 1 } else { 0 }} \{st}"
  match self {
    ForNumber7 if k == 7 =>
      // Else there are two with number 7 in the end.
      if makes_first {
        "1 0 0 free, \{made}"
      } else {
        "refused"
      }
    ForNumber7 => "1 0 0 free, \{made}, 7 0 1 free"
    WithOne(_) | ThatAreTaken(_) => "1 0 0 free, \{made}"
    ForTheTotal => "1 0 \{if found { 1 } else { 0 }} taken, \{made}"
  }
}

///|
fn lockers(
  at_once : AtOnce,
  looks : Looks,
  turns : (Int32, Int32)?,
  other_first~ : Bool,
) -> @m.Module {
  let f = locker.f
  let (makes_at, looks_at) = match turns {
    Some((i, j)) => (Some(i), Some(j))
    None => (None, None)
  }
  let make = (k : Int64, e : @m.Event[Locker, HandOut], i : HandOut) => {
    locker_pen.or_born([f.room.matches(e[i.room]), f.k.matches(@m.lit(k))], [
      f.n.from(@m.lit(0L)),
      f.m.from(@m.lit(0L)),
      f.st.born(Free),
    ])
  }
  let hand : @m.Interaction[HandOut, Unit, @m.System] = @m.interaction(
    "HandOut",
    who=@m.system,
    outcome=@m.done(),
    i => {
      let why = "for this example"
      {
        room: i.arg_row(
          "room",
          locker_room.name,
          missing=locker_no,
          on_its_own=why,
        ),
        one: i.arg_row("one", locker.name, missing=locker_no, on_its_own=why),
      }
    },
  )
  @m.module_("lockers", [locker_room.part(), locker.part(), hand.part()], wires=w => {
    w.when_asked(hand, (i, _) => {
      let skip = @m.skip(why="it is another")
      let makes = @m.at(locker, e => make(5L, e, i), (x, _) => {
        in_its_turn(
          locker_pen,
          makes_at,
          @m.always(
            locker_pen.apply(
              match at_once {
                TheSame => x.set(f.n, @m.lit(0L))
                GetsNumber7 => x.set(f.k, @m.lit(7L))
                GetsOne => x.set(f.n, @m.lit(1L))
                IsTaken =>
                  x.moves(f.st, from=[Free], to=Taken, or_refuse=locker_no)
              },
            ),
          ),
        )
      })
      let holds = (x : @m.Raw[Locker, HandOut]) => {
        if looks is WithOne(_) {
          @m.lit(0L).less(x[f.n])
        } else {
          x[f.st].among([Taken])
        }
      }
      let holds_for = (x : @m.Host[Locker, HandOut]) => {
        if looks is WithOne(_) {
          @m.lit(0L).less(x[f.n])
        } else {
          x[f.st].among([Taken])
        }
      }
      let goes_through = (by_set : Bool) => {
        @m.each(
          locker,
          within=f.room,
          of=e => e[i.room],
          where_=(x, _) => if by_set { holds(x) } else { @m.lit(true) },
          through=locker_pen.rows_in_turn(by=[f.k.rising()]),
          rows=@m.WithNew,
          (x, _) => {
            let then = locker_pen.apply(x.set(f.m, @m.lit(1L)))
            in_its_turn(
              locker_pen,
              looks_at,
              if by_set {
                @m.always(then)
              } else {
                @m.when(holds_for(x), then).otherwise(skip)
              },
            )
          },
        )
      }
      let other = match looks {
        ForNumber7 =>
          @m.at(locker, e => make(7L, e, i), (x, _) => {
            in_its_turn(
              locker_pen,
              looks_at,
              @m.always(locker_pen.apply(x.set(f.m, @m.lit(1L)))),
            )
          })
        WithOne(by_set) | ThatAreTaken(by_set) => goes_through(by_set)
        ForTheTotal =>
          @m.at(locker, e => @m.by_id(e[i.one]), (x, _) => {
            in_its_turn(
              locker_pen,
              looks_at,
              @m.always(
                locker_pen.apply(
                  x.moves(f.st, from=[Free], to=Taken, or_refuse=locker_no),
                  more=[x.set(f.m, x[f.room.then(locker_room.f.taken)])],
                ),
              ),
            )
          })
      }
      let both = [makes, other]
      if other_first {
        both.rev()
      } else {
        both
      }
    })
    w.compute(
      locker_room.f.taken,
      @m.count(locker, by=f.room, where_=x => x[f.st].among([Taken])),
    )
  })
}

///|
/// `turns`: the places of the one that makes the locker and of the other, where they are said. `other_first`: the
/// other is listed first.
async fn lockers_come_to(
  store : @app.Store,
  at_once : AtOnce,
  looks : Looks,
  turns : (Int32, Int32)?,
  other_first~ : Bool,
  asks~ : String = "",
) -> String {
  let trial = opened([lockers(at_once, looks, turns, other_first~)], store)
  let at = trial.seed(locker_room, [])
  let one = trial.seed(locker, [
    @trial.holds(locker.f.room, at),
    @trial.holds(locker.f.k, 1L),
    @trial.holds(locker.f.n, 0L),
    @trial.holds(locker.f.m, 0L),
    @trial.holds(locker.f.st, Free),
  ])
  let cap = trial.under().env.cap
  let got = outcome(
    trial,
    asks~,
    () => {
      ignore(
        @engine.dispatch(
          trial.under(),
          Asked(
            interaction="HandOut",
            by={
              kind: System,
              name: "system",
              id: "the clerk",
              claims: [],
              layers: [],
              until: None,
            },
            cells={ "room": Text(at.text(cap)), "one": Text(one.text(cap)) },
            seen={},
          ),
        ),
      )
    },
    () => {
      found(
        trial,
        "SELECT \"k\", \"n\", \"m\", \"st\" FROM \{@names.table("Locker")} ORDER BY 1",
      )
    },
  )
  let late = held_late(trial)
  trial.close()
  "\{got}\{late}"
}

///|
async test "a new row is what the rule that makes it leaves, and not only what it is born with" {
  for at_once in [AtOnce::TheSame, GetsNumber7, GetsOne, IsTaken] {
    for
      looks in [
        Looks::ForNumber7,
        WithOne(false),
        WithOne(true),
        ThatAreTaken(false),
        ThatAreTaken(true),
        ForTheTotal,
      ] {
      let name = "\{@debug.to_string(at_once)}, \{@debug.to_string(looks)}"
      let meets = looks.meets(at_once)
      if !meets {
        assert_eq(looks.by_hand(at_once, true), looks.by_hand(at_once, false))
      }
      let unsaid = "needs an order"
      on_both("\{name}: what it is asked for", unsaid, store => {
        lockers_come_to(
          store,
          at_once,
          looks,
          None,
          other_first=false,
          asks="HandOut#1 ; HandOut#2: \{looks.at(at_once)}",
        )
      })
      for other_first in [false, true] {
        for
          case in [
            (None, unsaid),
            (Some((0, 1)), looks.by_hand(at_once, true)),
            (Some((1, 0)), looks.by_hand(at_once, false)),
          ] {
          let (turns, expect) = case
          assert_eq(
            lockers_come_to(
              @app.sqlite(":memory:"),
              at_once,
              looks,
              turns,
              other_first~,
            ),
            expect,
            msg="\{name}, \{@debug.to_string(turns)}",
          )
        }
      }
    }
  }
}
