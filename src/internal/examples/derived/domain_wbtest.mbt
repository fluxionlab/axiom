// Parcels in depots. Each act that a decision hands over does one thing to one parcel, so that one dispatch can do
// anything to any of them, and to one of them twice.

///|
enum Phase {
  In
  Out
}

///|
impl @m.Choice for Phase with fn text(self) {
  match self {
    In => "in"
    Out => "out"
  }
}

///|
impl @m.State for Phase with fn next(self) {
  match self {
    In => [Out]
    Out => [In]
  }
}

///|
enum Presence {
  Here
  Left
}

///|
impl @m.Choice for Presence with fn text(self) {
  match self {
    Here => "here"
    Left => "left"
  }
}

///|
impl @m.State for Presence with fn next(self) {
  match self {
    Here => [Left]
    Left => []
  }
}

///|
let taken : @m.Refusal = @m.refusal("taken", status=409)

///|
struct Person {
  no : @m.Field[Person, Int64, @m.Fixed]
  presence : @m.Field[Person, Presence, @m.Staged]
}

///|
/// Whoever leaves is erased.
let person_pen : @m.Pen[Person] = @m.pen(@m.name("Person"), c => {
  no: c.col("no", @m.int),
  presence: c.erases(c.state("presence", all=[Here, Left], born=[Here]), on=[
    Left,
  ]),
})

///|
let person : @m.Entity[Person] = person_pen.entity()

///|
struct Depot {
  no : @m.Field[Depot, Int64, @m.Fixed]
  level : @m.Field[Depot, Int64, @m.Mutable]
  /// Of the parcels that belong here.
  own : Counted
  /// Of those that are here now, wherever they belong.
  at_now : Counted
}

///|
/// What is computed of parcels, told which are meant. All but `every` go by those that are in.
struct Counted {
  every : @m.Field[Depot, Int64, @m.Derived]
  many : @m.Field[Depot, Int64, @m.Derived]
  /// How many times what each costs, all together.
  worth : @m.Field[Depot, Int64, @m.Derived]
  /// The price of the one that comes first, and of the one that comes last.
  last : @m.Field[Depot, Int64?, @m.Derived]
  first : @m.Field[Depot, Int64?, @m.Derived]
  /// What is written on them.
  last_note : @m.Field[Depot, String?, @m.Derived]
  first_note : @m.Field[Depot, String?, @m.Derived]
}

///|
fn plain() -> @m.Type[String] {
  @m.not_personal(
    @m.text(least=0, most=50),
    why="what is personal is taken out",
  )
}

///|
fn counted(c : @m.Columns[Depot], name : String) -> Counted {
  {
    every: c.derived("\{name}_every", @m.int),
    many: c.derived("\{name}_many", @m.int),
    worth: c.derived("\{name}_worth", @m.int),
    last: c.derived("\{name}_last", @m.opt(@m.int)),
    first: c.derived("\{name}_first", @m.opt(@m.int)),
    last_note: c.derived("\{name}_last_note", @m.opt(plain())),
    first_note: c.derived("\{name}_first_note", @m.opt(plain())),
  }
}

///|
let depot_pen : @m.Pen[Depot] = @m.pen(@m.name("Depot"), c => {
  no: c.col("no", @m.int),
  level: c.mutable("level", @m.int),
  own: counted(c, "own"),
  at_now: counted(c, "now"),
})

///|
let depot : @m.Entity[Depot] = depot_pen.entity()

///|
struct Parcel {
  depot : @m.Field[Parcel, @m.Id[Depot], @m.Link]
  owner : @m.Field[Parcel, @m.Id[Person], @m.Link]
  no : @m.Field[Parcel, Int64, @m.Fixed]
  qty : @m.Field[Parcel, Int64, @m.Mutable]
  price : @m.Field[Parcel, Int64, @m.Mutable]
  rank : @m.Field[Parcel, Int64, @m.Mutable]
  note : @m.Field[Parcel, @m.Personal[String], @m.Mutable]
  phase : @m.Field[Parcel, Phase, @m.Staged]
  /// The depot it is at now, if at any, and the level of that one.
  now : @m.Field[Parcel, @m.Points[Depot]?, @m.Kept]
  level : @m.Field[Parcel, Int64?, @m.Derived]
  /// The level as a rule has seen it.
  seen : @m.Field[Parcel, Int64?, @m.Kept]
}

///|
let parcel_pen : @m.Pen[Parcel] = @m.pen(
  @m.name("Parcel"),
  c => {
    let owner = c.refers("owner_id", person.name)
    {
      depot: c.refers("depot_id", depot.name),
      owner,
      no: c.col("no", @m.int),
      qty: c.mutable("qty", @m.int),
      price: c.mutable("price", @m.int),
      rank: c.mutable("rank", @m.int),
      note: c.held_by(
        c.mutable("note", @m.personal(@m.text(least=1, most=50))),
        owner,
      ),
      phase: c.state("phase", all=[In, Out], born=[In, Out]),
      now: c.kept(
        "now_id",
        @m.opt(@m.points_to(depot.name, why="it is moved about")),
        starts=None,
      ),
      level: c.derived("level", @m.opt(@m.int)),
      seen: c.kept("seen", @m.opt(@m.int), starts=None),
    }
  },
  keys=f => [@m.key([f.no.col()], or_refuse=taken)],
)

///|
let parcel : @m.Entity[Parcel] = parcel_pen.entity()

///|
/// What an act does.
#derive(Eq)
enum What {
  Counts
  Costs
  Ranks
  Notes
  Turns
  /// It is brought to a depot, or taken away from where it is.
  Moves
  Away
  /// What the level is of where it is now is written down.
  Looks
  Goes
  /// A new one is there.
  Comes
  /// Another like this one is there.
  Doubles
  /// The level of a depot is another.
  Lifts
  /// Whoever it says leaves.
  Leaves
}

///|
impl @m.Choice for What with fn text(self) {
  match self {
    Counts => "counts"
    Costs => "costs"
    Ranks => "ranks"
    Notes => "notes"
    Turns => "turns"
    Moves => "moves"
    Away => "away"
    Looks => "looks"
    Goes => "goes"
    Comes => "comes"
    Doubles => "doubles"
    Lifts => "lifts"
    Leaves => "leaves"
  }
}

///|
let whats : Array[What] = [
  Counts,
  Costs,
  Ranks,
  Notes,
  Turns,
  Moves,
  Away,
  Looks,
  Goes,
  Comes,
  Doubles,
  Lifts,
  Leaves,
]

///|
struct Act {
  /// Its turn.
  nth : @m.Field[Act, Int64, @m.Fixed]
  what : @m.Field[Act, What, @m.Fixed]
  /// The parcel, the depot and the person it may be about. Where it is about no parcel, none has this number.
  parcel : @m.Field[Act, Int64, @m.Fixed]
  depot : @m.Field[Act, @m.Id[Depot], @m.Link]
  who : @m.Field[Act, @m.Id[Person], @m.Link]
  n : @m.Field[Act, Int64, @m.Fixed]
  /// The number of the one it makes.
  makes : @m.Field[Act, Int64, @m.Fixed]
}

///|
let act : @m.Entity[Act] = @m.entity(@m.name("Act"), c => {
  nth: c.col("nth", @m.int),
  what: c.col("what", @m.one_of(whats)),
  parcel: c.col("parcel", @m.int),
  depot: c.refers("depot_id", depot.name),
  who: c.refers("who_id", person.name),
  n: c.col("n", @m.int),
  makes: c.col("makes", @m.int),
})

///|
struct Doing {
  /// Of each act what it does, the parcel, the number, and the number of the one it makes.
  acts : @m.Field[Doing, Array[Array[Int64]], @m.Told]
  depots : @m.Field[Doing, Array[@m.Id[Depot]], @m.Told]
  who : @m.Field[Doing, Array[@m.Id[Person]], @m.Told]
  rows : @m.Appends[Doing, Act]
}

///|
let doing : @m.Interaction[Doing, Unit, @m.System] = @m.interaction(
  "Doing",
  who=@m.system,
  outcome=@m.done(),
  i => {
    acts: i.arg("acts", @m.list(@m.list(@m.int))),
    depots: i.arg_ids("depot_ids", depot.name, @m.anyones(), may_repeat=true),
    who: i.arg_ids("who_ids", person.name, @m.anyones(), may_repeat=true),
    rows: i.appends(act),
  },
  decide=(_, args, i) => {
    let depots = args[i.depots]
    let who = args[i.who]
    args[i.acts].mapi((nth, one) => {
      i.rows.row([
        act.f.nth.to(nth.to_int64()),
        act.f.what.to(whats[one[0].to_int()]),
        act.f.parcel.to(one[1]),
        act.f.depot.to(depots[nth]),
        act.f.who.to(who[nth]),
        act.f.n.to(one[2]),
        act.f.makes.to(one[3]),
      ])
    })
  },
  does=(_, _) => [],
)

///|
fn[H, V] does_(effect : @m.Effect[H, V]) -> @m.Then[H, V] {
  @m.apply(effect)
}

///|
/// One after the other, as the acts say.
fn[H] by_turn(
  step : @m.Step[Act],
  place : Int32,
  _ : @m.Name[H],
) -> @m.Step[Act] {
  step.in_turn(place~, by=(e : @m.Event[H, Act]) => [e[act.f.nth].first_least()])
}

///|
fn of_acts(w : @m.Wiring) -> Unit {
  w.on(act.born(), [
    by_turn(
      @m.at(
        parcel,
        e => {
          @m.by_key([parcel.f.no.matches(e[act.f.parcel])], missing=@m.skip())
        },
        (x, e) => {
          let is_ = (what : What) => e[act.f.what].among([what])
          let f = parcel.f
          @m.when(is_(Counts), does_(x.set(f.qty, e[act.f.n])))
          .when(is_(Costs), does_(x.set(f.price, e[act.f.n])))
          .when(is_(Ranks), does_(x.set(f.rank, e[act.f.n])))
          .when(
            is_(Notes),
            does_(
              x.set(
                f.note,
                @m.choose(
                  e[act.f.n].less(@m.lit(4L)),
                  @m.lit("few"),
                  @m.lit("many"),
                ).as_personal(),
              ),
            ),
          )
          .when(
            is_(Turns) & x[f.phase].among([In]),
            does_(x.moves(f.phase, from=[In], to=Out)),
          )
          .when(is_(Turns), does_(x.moves(f.phase, from=[Out], to=In)))
          .when(
            is_(Moves),
            does_(x.set(f.now, @m.some(e[act.f.depot].pointer()))),
          )
          .when(is_(Away), does_(x.set(f.now, @m.none())))
          .when(is_(Looks), does_(x.set(f.seen, x[f.level])))
          .when(is_(Goes), does_(x.remove()))
          .when(
            is_(Doubles),
            does_(
              @m.born(parcel, a => {
                [
                  f.depot.from(a[f.depot]),
                  f.owner.from(a[f.owner]),
                  f.no.from(e[act.f.makes]),
                  f.qty.from(e[act.f.n]),
                  f.price.from(a[f.price]),
                  f.rank.from(a[f.rank]),
                  f.note.from(@m.lit("double").as_personal()),
                  f.phase.born(In),
                ]
              }),
            ),
          )
          .otherwise(@m.skip())
        },
      ),
      0,
      parcel.name,
    ),
    by_turn(
      @m.at(depot, e => @m.by_id(e[act.f.depot]), (x, e) => {
        let f = parcel.f
        @m.when(
          e[act.f.what].among([Comes]),
          does_(
            @m.born(parcel, _ => {
              [
                f.depot.from(x.id()),
                f.owner.from(e[act.f.who]),
                f.no.from(e[act.f.makes]),
                f.qty.from(e[act.f.n]),
                f.price.from(e[act.f.n]),
                f.rank.from(e[act.f.n]),
                f.note.from(@m.lit("new").as_personal()),
                f.phase.born(In),
              ]
            }),
          ),
        )
        .when(
          e[act.f.what].among([Lifts]),
          does_(x.set(depot.f.level, e[act.f.n])),
        )
        .otherwise(@m.skip())
      }),
      1,
      depot.name,
    ),
    by_turn(
      @m.at(person, e => @m.by_id(e[act.f.who]), (x, e) => {
        @m.when(
          e[act.f.what].among([Leaves]) & x[person.f.presence].among([Here]),
          does_(x.moves(person.f.presence, from=[Here], to=Left)),
        ).otherwise(@m.skip())
      }),
      2,
      person.name,
    ),
  ])
  // What has gone out is changed once more, in the layer after.
  w.on(parcel.f.phase.enters(Out), [
    @m.at(parcel, _ => @m.own_row(), (x, _) => {
      @m.always(does_(x.set(parcel.f.qty, x[parcel.f.qty] + @m.lit(1L))))
    }),
  ])
}

///|
fn[K : @m.Belongs] of_these(
  w : @m.Wiring,
  into : Counted,
  by : @m.Field[Parcel, @m.Id[Depot], K],
) -> Unit {
  let f = parcel.f
  let where_ = (x : @m.Raw[Parcel, @m.Plain]) => x[f.phase].among([In])
  let price = (x : @m.Raw[Parcel, @m.Plain]) => x[f.price]
  let worth = (x : @m.Raw[Parcel, @m.Plain]) => x[f.price].times(x[f.qty])
  let note = (x : @m.Raw[Parcel, @m.Plain]) => x[f.note].or_erased(@m.lit(""))
  let order = (x : @m.Raw[Parcel, @m.Plain]) => x[f.rank]
  w.compute(into.every, @m.count(parcel, by~))
  w.compute(into.many, @m.count(parcel, by~, where_~))
  w.compute(into.worth, @m.sum(parcel, by~, value=worth, where_~))
  w.compute(into.last, @m.latest(parcel, by~, value=price, order~, where_~))
  w.compute(into.first, @m.earliest(parcel, by~, value=price, order~, where_~))
  w.compute(into.last_note, @m.latest(parcel, by~, value=note, order~, where_~))
  w.compute(
    into.first_note,
    @m.earliest(parcel, by~, value=note, order~, where_~),
  )
}

///|
fn of_depots(w : @m.Wiring) -> Unit {
  let f = parcel.f
  of_these(w, depot.f.own, f.depot)
  of_these(w, depot.f.at_now, f.now.maybe_pointed())
  w.compute(f.level, @m.lookup(f.now.maybe_now_then(depot.f.level)))
}

///|
struct Told_ {
  no : @m.Field[Told_, Int64, @m.Shown]
  level : @m.Field[Told_, Int64?, @m.Shown]
}

///|
/// What a read sees of it: the level is in no row.
let levels : @m.Query[Told_] = {
  let all = @m.grant(
    "all",
    of=parcel,
    to=@m.anyone,
    allows=(_, _) => @m.lit(true),
    shows=f => [f.no.see(), f.level.see()],
  )
  @m.query("Levels", of=parcel, under=[all], at_most=200, q => {
    no: q.shows("no", parcel.f.no),
    level: q.shows("level", parcel.f.level),
  })
}

///|
let parts : Array[@m.Part] = [
  person.part(),
  depot.part(),
  parcel.part(),
  act.part(),
  doing.part(),
  levels.part(),
]

///|
let depots : @m.Module = @m.module_("depots", parts, wires=w => {
  of_acts(w)
  of_depots(w)
})
