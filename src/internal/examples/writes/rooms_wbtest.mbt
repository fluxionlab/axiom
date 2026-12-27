// A room is let to one at a time. Booking, moving, changing places, giving up and coming back: none of
// them looks whether the room is free, for the entity says once that no two stays overlap.
//
// Two wishes that sound alike are not the same. "Who would overlap is refused" is this one. "Tell him that
// it overlaps, and take it all the same if he says so" is not: there two rows may overlap, so nothing
// may be declared, and a decision counts those in the way and hands the number over.

///|
enum StayState {
  Kept
  GivenUp
}

///|
impl @m.Choice for StayState with fn text(self) {
  match self {
    Kept => "kept"
    GivenUp => "given_up"
  }
}

///|
impl @m.State for StayState with fn next(self) {
  match self {
    Kept => [GivenUp]
    GivenUp => [Kept]
  }
}

///|
struct Room {
  name : @m.Field[Room, String, @m.Fixed]
}

///|
let room_pen : @m.Pen[Room] = @m.pen(@m.name("Room"), c => {
  name: c.col("name", short),
})

///|
let room : @m.Entity[Room] = room_pen.entity()

///|
struct Stay {
  room : @m.Field[Stay, @m.Id[Room], @m.Link]
  from : @m.Field[Stay, @m.Time, @m.Mutable]
  /// Whoever does not say when he goes stays for good.
  until : @m.Field[Stay, @m.Time?, @m.Mutable]
  state : @m.Field[Stay, StayState, @m.Staged]
}

///|
let room_taken : @m.Refusal = @m.refusal("room_taken")

///|
let one_twice : @m.Refusal = @m.refusal("one_twice")

///|
let stay_pen : @m.Pen[Stay] = @m.pen(
  @m.name("Stay"),
  c => {
    room: c.refers("room_id", room.name),
    from: c.mutable("from", @m.time),
    until: c.mutable("until", @m.opt(@m.time)),
    state: c.state("state", all=[Kept, GivenUp], born=[Kept]),
  },
  apart=s => {
    [
      @m.no_overlap(
        [s.room.col()],
        from=s.from,
        until=s.until,
        while_=s.state.in_([Kept]),
        or_refuse=room_taken,
      ),
    ]
  },
)

///|
let stay : @m.Entity[Stay] = stay_pen.entity()

///|
struct TakeRoom {
  room : @m.Field[TakeRoom, @m.Id[Room], @m.Told]
  from : @m.Field[TakeRoom, @m.Time, @m.Told]
  until : @m.Field[TakeRoom, @m.Time?, @m.Told]
  stays : @m.Appends[TakeRoom, Stay]
}

///|
let take_room : @m.Interaction[TakeRoom, Unit, @m.System] = @m.interaction(
  "TakeRoom",
  who=@m.system,
  outcome=@m.done(),
  i => {
    room: i.arg_id("room_id", room.name, @m.anyones()),
    from: i.arg("from", @m.time),
    until: i.arg("until", @m.opt(@m.time)),
    stays: i.appends(stay),
  },
  decide=(_, args, i) => {
    [
      stay_pen.row(i.stays, [
        stay.f.room.to(args[i.room]),
        stay.f.from.to(args[i.from]),
        stay.f.until.to(args[i.until]),
        stay.f.state.born(Kept),
      ]),
    ]
  },
)

///|
struct MoveStay {
  stay : @m.Field[MoveStay, @m.Id[Stay], @m.Told]
  from : @m.Field[MoveStay, @m.Time, @m.Told]
  until : @m.Field[MoveStay, @m.Time?, @m.Told]
}

///|
/// Puts the stay that `which` names to the time that is told beside it.
fn[I] put_to(
  which : @m.Field[I, @m.Id[Stay], @m.Told],
  from : @m.Field[I, @m.Time, @m.Told],
  until : @m.Field[I, @m.Time?, @m.Told],
  place~ : Int32 = 0,
) -> @m.Step[I] {
  @m.at(stay, e => @m.by_id(e[which], missing=@m.refuse(not_now)), (s, e) => {
    stay_pen.in_turn(
      place~,
      @m.always(
        stay_pen.apply(s.set(stay.f.from, e[from]), more=[
          s.set(stay.f.until, e[until]),
        ]),
      ),
    )
  })
}

///|
let move_stay : @m.Interaction[MoveStay, Unit, @m.System] = @m.interaction(
  "MoveStay",
  who=@m.system,
  outcome=@m.done(),
  i => {
    stay: i.arg_id("stay_id", stay.name, @m.anyones()),
    from: i.arg("from", @m.time),
    until: i.arg("until", @m.opt(@m.time)),
  },
)

///|
fn move_stay_rules(
  i : MoveStay,
  _ : @m.Me[MoveStay, @m.System],
) -> Array[@m.Step[MoveStay]] {
  [put_to(i.stay, i.from, i.until)]
}

///|
/// Two change places: each is told where it goes. They are two, and that is said: of one that was named twice nothing
/// would tell where it goes in the end.
struct MoveTwo {
  one : @m.Field[MoveTwo, @m.Id[Stay], @m.Told]
  one_from : @m.Field[MoveTwo, @m.Time, @m.Told]
  one_until : @m.Field[MoveTwo, @m.Time?, @m.Told]
  other : @m.Field[MoveTwo, @m.Id[Stay], @m.Told]
  other_from : @m.Field[MoveTwo, @m.Time, @m.Told]
  other_until : @m.Field[MoveTwo, @m.Time?, @m.Told]
}

///|
let move_two : @m.Interaction[MoveTwo, Unit, @m.System] = @m.interaction(
  "MoveTwo",
  who=@m.system,
  outcome=@m.done(),
  i => {
    one: i.arg_id("one_id", stay.name, @m.anyones()),
    one_from: i.arg("one_from", @m.time),
    one_until: i.arg("one_until", @m.opt(@m.time)),
    other: i.arg_id(
      "other_id",
      stay.name,
      @m.anyones().on_its_own(why="two of different rooms do no harm"),
    ),
    other_from: i.arg("other_from", @m.time),
    other_until: i.arg("other_until", @m.opt(@m.time)),
  },
  checks=i => {
    [
      @m.check(
        x => @m.choose(x[i.one].equals(x[i.other]), @m.lit(false), @m.lit(true)),
        or_refuse=one_twice,
      ),
    ]
  },
)

///|
fn move_two_rules(
  i : MoveTwo,
  _ : @m.Me[MoveTwo, @m.System],
) -> Array[@m.Step[MoveTwo]] {
  [
    put_to(i.one, i.one_from, i.one_until),
    put_to(i.other, i.other_from, i.other_until, place=1),
  ]
}

///|
struct TurnStay {
  stay : @m.Field[TurnStay, @m.Id[Stay], @m.Told]
}

///|
/// Gives up a stay, or comes back to one that was given up.
fn turn_stay(name : String) -> @m.Interaction[TurnStay, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    stay: i.arg_id("stay_id", stay.name, @m.anyones()),
  })
}

///|
fn turn_stay_rules(
  i : TurnStay,
  from : StayState,
  to : StayState,
) -> Array[@m.Step[TurnStay]] {
  [
    @m.at(stay, e => @m.by_id(e[i.stay], missing=@m.refuse(not_now)), (s, _) => {
      @m.always(
        stay_pen.apply(
          s.moves(stay.f.state, from=[from], to~, or_refuse=not_now),
        ),
      )
    }),
  ]
}

///|
let give_up : @m.Interaction[TurnStay, Unit, @m.System] = turn_stay("GiveUp")

///|
let come_back : @m.Interaction[TurnStay, Unit, @m.System] = turn_stay(
  "ComeBack",
)

///|
let house : @m.Module = @m.module_(
  "house",
  [
    room.part(),
    stay.part(),
    take_room.part(),
    move_stay.part(),
    move_two.part(),
    give_up.part(),
    come_back.part(),
  ],
  wires=w => {
    w.when_asked(give_up, (i, _) => turn_stay_rules(i, Kept, GivenUp))
    w.when_asked(come_back, (i, _) => turn_stay_rules(i, GivenUp, Kept))
    w.when_asked(move_two, move_two_rules)
    w.when_asked(move_stay, move_stay_rules)
  },
)

///|
/// The moment `n` hours after the tests begin.
fn hour(n : Int32) -> @m.Time {
  @m.at_ms(start.ms() + n.to_int64() * 3_600_000L)
}

///|
/// Whoever works in the house, with one room to let.
priv struct House {
  app : @app.App
  by : @m.By[@m.System]
  room : @m.Id[Room]
}

///|
async fn House::open(t : @trial.Trial) -> House {
  {
    app: t.app(),
    by: t.door().system("the front desk"),
    room: t.seed(room, [@trial.holds(room.f.name, "blue")]),
  }
}

///|
async fn House::take(self : House, from : Int32, until : Int32?) -> @m.Id[Stay] {
  self.app
  .dispatch(take_room, by=self.by, [
    take_room.f.room.to(self.room),
    take_room.f.from.to(hour(from)),
    take_room.f.until.to(until.map(hour)),
  ])
  .born(stay)[0]
}

///|
async fn House::move_to(
  self : House,
  one : @m.Id[Stay],
  from : Int32,
  until : Int32?,
) -> Unit {
  ignore(
    self.app.dispatch(move_stay, by=self.by, [
      move_stay.f.stay.to(one),
      move_stay.f.from.to(hour(from)),
      move_stay.f.until.to(until.map(hour)),
    ]),
  )
}

///|
async fn House::move_both(
  self : House,
  one : (@m.Id[Stay], Int32, Int32?),
  other : (@m.Id[Stay], Int32, Int32?),
) -> Unit {
  ignore(
    self.app.dispatch(move_two, by=self.by, [
      move_two.f.one.to(one.0),
      move_two.f.one_from.to(hour(one.1)),
      move_two.f.one_until.to(one.2.map(hour)),
      move_two.f.other.to(other.0),
      move_two.f.other_from.to(hour(other.1)),
      move_two.f.other_until.to(other.2.map(hour)),
    ]),
  )
}

///|
async fn House::turn(
  self : House,
  what : @m.Interaction[TurnStay, Unit, @m.System],
  one : @m.Id[Stay],
) -> Unit {
  ignore(self.app.dispatch(what, by=self.by, [what.f.stay.to(one)]))
}

///|
/// On both databases, each time new. `unsaid`: opened though it is not said which of two rules is first.
async fn on_new(
  name : String,
  modules : Array[@m.Module],
  unsaid~ : Bool = false,
  f : async (@trial.Trial) -> Unit,
) -> Unit {
  let on = async fn(store : @app.Store) {
    let trial = if unsaid {
      opened_unsaid(modules, store)
    } else {
      @trial.Trial::open(modules, store~, starts_at=start)
    }
    f(trial)
    trial.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}

///|
async test "a room is let to one at a time, and nothing that is done looks whether it is free" {
  on_new("rooms", [house], async fn(t) {
    let house = House::open(t)
    let first = house.take(0, Some(2))
    // One leaves when the other comes.
    let second = house.take(2, Some(4))
    assert_eq(said_by(() => ignore(house.take(1, Some(3)))), "room_taken")
    assert_eq(said_by(() => ignore(house.take(3, None))), "room_taken")
    // Somebody who stays for good, and nobody after him.
    let last = house.take(4, None)
    assert_eq(said_by(() => ignore(house.take(1000, Some(1001)))), "room_taken")
    assert_eq(said_by(() => house.move_to(last, 3, None)), "room_taken")
    // The two change places: on the way one is where the other still is.
    assert_eq(
      said_by(() => house.move_both((first, 2, Some(4)), (second, 0, Some(2)))),
      "done",
    )
    assert_eq(t.row(stay, first).unwrap()[stay.f.from], hour(2))
    assert_eq(
      said_by(() => house.move_both((first, 6, Some(8)), (first, 8, Some(9)))),
      "one_twice",
    )
    // Given up, the room is free; and who comes back finds it taken.
    house.turn(give_up, last)
    let instead = house.take(10, Some(12))
    assert_eq(said_by(() => house.turn(come_back, last)), "room_taken")
    house.turn(give_up, instead)
    assert_eq(said_by(() => house.turn(come_back, last)), "done")
    // One that is over before it begins is no stay, and says so with the same code.
    assert_eq(said_by(() => house.move_to(second, 1, Some(0))), "room_taken")
    assert_eq(t.rows(stay).length(), 4)
  })
}

///|
async test "postgres: many want one room at once, and no two get it for the same time" {
  @bench.on_postgres("rooms_rush", async fn(url) {
    let t = @trial.Trial::open(
      [house],
      store=@app.postgres(url),
      starts_at=start,
    )
    let house = House::open(t)
    let green = {
      ..house,
      room: t.seed(room, [@trial.holds(room.f.name, "green")]),
    }
    let said : Map[String, Int32] = Map([])
    @async.with_task_group(fn(group) {
      for who in 0..<12 {
        group.spawn_bg(async fn() {
          let mut x = (who * 104729 + 1).reinterpret_as_uint()
          let next = (n : Int32) => {
            x = x * 1664525U + 1013904223U
            ((x >> 16) % n.reinterpret_as_uint()).reinterpret_as_int()
          }
          let mine : Array[@m.Id[Stay]] = []
          for _ in 0..<20 {
            let from = next(40)
            let until = Some(from + 1 + next(4))
            let what = next(6)
            let told = said_by(() => {
              if mine.length() < 2 || what < 2 {
                let where_ = if next(2) == 0 { house } else { green }
                mine.push(where_.take(from, until))
              } else if what == 2 {
                house.move_to(mine[next(mine.length())], from, until)
              } else if what == 3 {
                house.turn(give_up, mine[next(mine.length())])
              } else if what == 4 {
                house.turn(come_back, mine[next(mine.length())])
              } else {
                // Two of his, often of two rooms, that others are after in the other order.
                let one = next(mine.length())
                let other = (one + 1) % mine.length()
                house.move_both(
                  (mine[one], from, until),
                  (mine[other], next(40), None),
                )
              }
            })
            said[told] = said.get(told).unwrap_or(0) + 1
          }
        })
      }
    })
    let overlapping = t.under().env.driver.query(
      (
        #|SELECT a."id" FROM "Stay" a JOIN "Stay" b ON a."id" < b."id" AND a."room_id" = b."room_id"
        #|WHERE a."state" = 'kept' AND b."state" = 'kept' AND (b."until" IS NULL OR a."from" < b."until") AND (a."until" IS NULL OR b."from" < a."until")
      ),
      [],
    )
    t.close()
    assert_eq(overlapping.length(), 0)
    // Whoever is not let in is told why. The constraint alone would see to that as well; the lock of the room
    // is there so that no two wait for each other in a circle, which the database ends after a second.
    for what, _ in said {
      assert_true(what is ("done" | "room_taken" | "not_now"), msg=what)
    }
    assert_true(said["done"] > 20 && said["room_taken"] > 20)
  })
}
