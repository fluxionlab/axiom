// Rules that cause one another without end are stopped, and one that is done for very many rows is not: the one has
// nothing to do with how many rows there are.

///|
/// What comes of a reed being set.
#derive(Debug)
priv enum Goes {
  /// It sways to and fro: each of the two states leads to the other.
  ToAndFro
  /// Each new one makes another.
  MakesItsLike
  /// Each new one makes one of the other kind, and that one of this.
  ByTurns
  /// Each new one makes two, all in the same layer.
  MakesTwo
  /// It goes through all its stages, and there it ends.
  Grows_
  /// Nothing comes of it.
  Stands
}

///|
#derive(Eq)
priv enum Leans {
  East
  West
}

///|
impl @m.Choice for Leans with fn text(self) {
  match self {
    East => "east"
    West => "west"
  }
}

///|
impl @m.State for Leans with fn next(self) {
  match self {
    East => [West]
    West => [East]
  }
}

///|
/// How far it has grown.
#derive(Eq)
priv struct Stage(Int32)

///|
impl @m.Choice for Stage with fn text(self) {
  "s\{self.0}"
}

///|
impl @m.State for Stage with fn next(self) {
  if self.0 < 8 {
    [Stage(self.0 + 1)]
  } else {
    []
  }
}

///|
struct Reed {
  nr : @m.Field[Reed, Int64, @m.Fixed]
  leans : @m.Field[Reed, Leans, @m.Staged]
  stage : @m.Field[Reed, Stage, @m.Staged]
}

///|
let reed_pen : @m.Pen[Reed] = @m.pen(@m.name("Reed"), c => {
  nr: c.col("nr", @m.int),
  leans: c.state("leans", all=[East, West], born=[East]),
  stage: c.state("stage", all=Array::makei(9, i => Stage(i)), born=[Stage(0)]),
})

///|
let reed : @m.Entity[Reed] = reed_pen.entity()

///|
struct Rush {
  nr : @m.Field[Rush, Int64, @m.Fixed]
}

///|
let rush_pen : @m.Pen[Rush] = @m.pen(@m.name("Rush"), c => {
  nr: c.col("nr", @m.int),
})

///|
let rush : @m.Entity[Rush] = rush_pen.entity()

///|
struct Sets {
  many : @m.Field[Sets, Int64, @m.Told]
  reeds : @m.Appends[Sets, Reed]
}

///|
let sets : @m.Interaction[Sets, Unit, @m.System] = @m.interaction(
  "Sets",
  who=@m.system,
  outcome=@m.done(),
  i => { many: i.arg("many", @m.int), reeds: i.appends(reed), },
  decide=(_, args, i) => {
    let out = []
    for n in 0L..<args[i.many] {
      out.push(
        reed_pen.row(i.reeds, [
          reed.f.nr.to(n),
          reed.f.leans.born(East),
          reed.f.stage.born(Stage(0)),
        ]),
      )
    }
    out
  },
)

///|
fn Goes::pond(self : Goes) -> @m.Module {
  @m.module_(
    "pond",
    [
      reed.part(),
      rush.part(),
      sets.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      let f = reed.f
      let another = (_ : @m.Host[Reed, Reed]) => {
        reed_pen.births(_ => {
          [f.nr.from(@m.lit(1L)), f.leans.born(East), f.stage.born(Stage(0))]
        })
      }
      match self {
        ToAndFro => {
          w.on(f.leans.enters(East), [
            @m.at(reed, _ => @m.own_row(), (r, _) => {
              @m.always(reed_pen.apply(r.moves(f.leans, from=[East], to=West)))
            }),
          ])
          w.on(f.leans.enters(West), [
            @m.at(reed, _ => @m.own_row(), (r, _) => {
              @m.always(reed_pen.apply(r.moves(f.leans, from=[West], to=East)))
            }),
          ])
        }
        MakesItsLike =>
          w.on(reed.born(), [
            @m.at(reed, _ => @m.own_row(), (r, _) => @m.always(another(r))),
          ])
        MakesTwo =>
          w.on(reed.born(), [
            @m.at(reed, _ => @m.own_row(), (r, _) => @m.always(another(r))).in_turn(
              place=0,
              by=(_ : @m.Event[Reed, Reed]) => [],
            ),
            @m.at(reed, _ => @m.own_row(), (r, _) => @m.always(another(r))).in_turn(
              place=1,
              by=(_ : @m.Event[Reed, Reed]) => [],
            ),
          ])
        ByTurns => {
          w.on(reed.born(), [
            @m.at(reed, _ => @m.own_row(), (_, _) => {
              @m.always(rush_pen.births(_ => [rush.f.nr.from(@m.lit(1L))]))
            }),
          ])
          w.on(rush.born(), [
            @m.at(rush, _ => @m.own_row(), (_, _) => {
              @m.always(
                reed_pen.births(_ => {
                  [
                    f.nr.from(@m.lit(1L)),
                    f.leans.born(East),
                    f.stage.born(Stage(0)),
                  ]
                }),
              )
            }),
          ])
        }
        Grows_ =>
          for i in 0..<8 {
            w.on(f.stage.enters(Stage(i)), [
              @m.at(reed, _ => @m.own_row(), (r, _) => {
                @m.always(
                  reed_pen.apply(
                    r.moves(f.stage, from=[Stage(i)], to=Stage(i + 1)),
                  ),
                )
              }),
            ])
          }
        Stands => ()
      }
    },
  )
}

///|
/// They are stopped by the plan of what is held, in which a rule comes back to itself only once.
async test "rules that cause one another without end are stopped" {
  let out = []
  for goes in [ToAndFro, MakesItsLike, ByTurns, MakesTwo] {
    let yard = Yard::open(@driver.SqliteDriver::open_memory(), goes.pond(), [])
    let says = try
      yard.does(sets, yard.door.system("the yard"), [sets.f.many.to(1L)])
    catch {
      @run.Stop::Broken(why) => why
      error => "\{error}"
    } noraise {
      _ => "it is done"
    }
    out.push("\{@debug.to_string(goes)}: \{says}")
    assert_eq(yard.rows_of("Reed"), 0)
    yard.watched.under.close()
  }
  inspect(
    out.join("\n"),
    content=(
      #|ToAndFro: pond: Reed.leans enters west#1 has something to do once more, and it is itself that has caused it: Sets > pond: Reed.leans enters east#1 > pond: Reed.leans enters west#1 > pond: Reed.leans enters east#1 > pond: Reed.leans enters west#1. How often it would go round cannot be told beforehand, so no more of it is held, and all of it is stopped. Let a condition end it before that, let one rule deal with all the rows as a set, or go on with the rest in another dispatch (a timer)
      #|MakesItsLike: pond: Reed born#1 has something to do once more, and it is itself that has caused it: Sets > pond: Reed born#1 > pond: Reed born#1. How often it would go round cannot be told beforehand, so no more of it is held, and all of it is stopped. Let a condition end it before that, let one rule deal with all the rows as a set, or go on with the rest in another dispatch (a timer)
      #|ByTurns: pond: Reed born#1 has something to do once more, and it is itself that has caused it: Sets > pond: Reed born#1 > pond: Rush born#1 > pond: Reed born#1. How often it would go round cannot be told beforehand, so no more of it is held, and all of it is stopped. Let a condition end it before that, let one rule deal with all the rows as a set, or go on with the rest in another dispatch (a timer)
      #|MakesTwo: pond: Reed born#1 has something to do once more, and it is itself that has caused it: Sets > pond: Reed born#1 > pond: Reed born#1. How often it would go round cannot be told beforehand, so no more of it is held, and all of it is stopped. Let a condition end it before that, let one rule deal with all the rows as a set, or go on with the rest in another dispatch (a timer)

    ),
  )
}

///|
/// More than ten thousand times a rule is done, and more than five thousand rows are written: neither says that
/// anything goes round without end.
async test "a dispatch is about as many rows as there are" {
  for case in [(Goes::Grows_, 1300, "s8"), (Stands, 5200, "s0")] {
    let (goes, many, stage) = case
    on_both(under => Yard::open(under, goes.pond(), []), async fn(yard) {
      ignore(
        yard.does(sets, yard.door.system("the yard"), [
          sets.f.many.to(many.to_int64()),
        ]),
      )
      let found = yard.watched.under.query(
        "SELECT \"id\" FROM \"Reed\" WHERE \"stage\" = '\{stage}'",
        [],
      )
      assert_eq(found.length(), many)
    })
  }
}
