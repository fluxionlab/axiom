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
/// Everything about a depot is computed from its parcels. All but `every` go by those that are in.
struct Depot {
  no : @m.Field[Depot, Int64, @m.Fixed]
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
let depot_pen : @m.Pen[Depot] = @m.pen(
  @m.name("Depot"),
  c => {
    no: c.col("no", @m.int),
    every: c.derived("every", @m.int),
    many: c.derived("many", @m.int),
    worth: c.derived("worth", @m.int),
    last: c.derived("last", @m.opt(@m.int)),
    first: c.derived("first", @m.opt(@m.int)),
    last_note: c.derived("last_note", @m.opt(plain())),
    first_note: c.derived("first_note", @m.opt(plain())),
  },
  keys=f => [@m.key([f.no.col()], or_refuse=taken)],
)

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
    }
  },
  keys=f => [@m.key([f.no.col()], or_refuse=taken)],
)

///|
let parcel : @m.Entity[Parcel] = parcel_pen.entity()

///|
/// What an act does.
enum What {
  Counts
  Costs
  Ranks
  Notes
  Turns
  Goes
  /// A new one is there.
  Comes
  /// Another like this one is there.
  Doubles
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
    Goes => "goes"
    Comes => "comes"
    Doubles => "doubles"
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
  Goes,
  Comes,
  Doubles,
  Leaves,
]

///|
struct Act {
  /// Its turn.
  nth : @m.Field[Act, Int64, @m.Fixed]
  what : @m.Field[Act, What, @m.Fixed]
  /// The parcel, the depot and the person it is about. Of what it is not about there is none with this number.
  parcel : @m.Field[Act, Int64, @m.Fixed]
  depot : @m.Field[Act, Int64, @m.Fixed]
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
  depot: c.col("depot", @m.int),
  who: c.refers("who_id", person.name),
  n: c.col("n", @m.int),
  makes: c.col("makes", @m.int),
})

///|
struct Doing {
  /// Of each act what it does, the parcel, the depot, the number, and the number of the one it makes.
  acts : @m.Field[Doing, Array[Array[Int64]], @m.Told]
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
    who: i.arg_ids("who_ids", person.name, @m.anyones(), may_repeat=true),
    rows: i.appends(act),
  },
  decide=(_, args, i) => {
    let who = args[i.who]
    args[i.acts].mapi((nth, one) => {
      i.rows.row([
        act.f.nth.to(nth.to_int64()),
        act.f.what.to(whats[one[0].to_int()]),
        act.f.parcel.to(one[1]),
        act.f.depot.to(one[2]),
        act.f.who.to(who[nth]),
        act.f.n.to(one[3]),
        act.f.makes.to(one[4]),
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
      @m.at(
        depot,
        e => @m.by_key([depot.f.no.matches(e[act.f.depot])], missing=@m.skip()),
        (x, e) => {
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
          ).otherwise(@m.skip())
        },
      ),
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
fn of_depots(w : @m.Wiring) -> Unit {
  let f = parcel.f
  let in_ = (x : @m.Raw[Parcel, @m.Plain]) => x[f.phase].among([In])
  let price = (x : @m.Raw[Parcel, @m.Plain]) => x[f.price]
  let note = (x : @m.Raw[Parcel, @m.Plain]) => x[f.note].or_erased(@m.lit(""))
  let order = (x : @m.Raw[Parcel, @m.Plain]) => x[f.rank]
  let by = f.depot
  w.compute(depot.f.every, @m.count(parcel, by~))
  w.compute(depot.f.many, @m.count(parcel, by~, where_=in_))
  w.compute(
    depot.f.worth,
    @m.sum(parcel, by~, value=x => price(x).times(x[f.qty]), where_=in_),
  )
  w.compute(
    depot.f.last,
    @m.latest(parcel, by~, value=price, order~, where_=in_),
  )
  w.compute(
    depot.f.first,
    @m.earliest(parcel, by~, value=price, order~, where_=in_),
  )
  w.compute(
    depot.f.last_note,
    @m.latest(parcel, by~, value=note, order~, where_=in_),
  )
  w.compute(
    depot.f.first_note,
    @m.earliest(parcel, by~, value=note, order~, where_=in_),
  )
}

///|
let parts : Array[@m.Part] = [
  person.part(),
  depot.part(),
  parcel.part(),
  act.part(),
  doing.part(),
]

///|
let depots : @m.Module = @m.module_("depots", parts, wires=w => {
  of_acts(w)
  of_depots(w)
})
