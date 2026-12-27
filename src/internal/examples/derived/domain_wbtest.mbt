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
let taken : @m.Refusal = @m.refusal("taken")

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
  own : Counted[Depot]
  /// Of those that are here now, wherever they belong.
  at_now : Counted[Depot]
  /// How many spots there are of it, and what their tags come to together.
  spots : @m.Field[Depot, Int64, @m.Derived]
  tags : @m.Field[Depot, Int64, @m.Derived]
}

///|
/// What is computed of parcels, told which are meant. All but `every` go by those that are in.
struct Counted[E] {
  every : @m.Field[E, Int64, @m.Derived]
  many : @m.Field[E, Int64, @m.Derived]
  /// How many times what each costs, all together.
  worth : @m.Field[E, Int64, @m.Derived]
  /// The price of the one that comes first, and of the one that comes last.
  last : @m.Field[E, Int64?, @m.Derived]
  first : @m.Field[E, Int64?, @m.Derived]
  /// What is written on them.
  last_note : @m.Field[E, String?, @m.Derived]
  first_note : @m.Field[E, String?, @m.Derived]
  /// Of those that are in and not dear: how many there are in all, and how many of the one that comes last. What is
  /// gone by can become another here, and it counts all the same.
  cheap : @m.Field[E, Int64, @m.Derived]
  last_cheap : @m.Field[E, Int64?, @m.Derived]
}

///|
fn plain() -> @m.Type[String] {
  @m.not_personal(
    @m.text(least=0, most=50),
    why="what is personal is taken out",
  )
}

///|
fn[E] counted(c : @m.Columns[E], name : String) -> Counted[E] {
  {
    every: c.derived("\{name}_every", @m.int),
    many: c.derived("\{name}_many", @m.int),
    worth: c.derived("\{name}_worth", @m.int),
    last: c.derived("\{name}_last", @m.opt(@m.int)),
    first: c.derived("\{name}_first", @m.opt(@m.int)),
    last_note: c.derived("\{name}_last_note", @m.opt(plain())),
    first_note: c.derived("\{name}_first_note", @m.opt(plain())),
    cheap: c.derived("\{name}_cheap", @m.int),
    last_cheap: c.derived("\{name}_last_cheap", @m.opt(@m.int)),
  }
}

///|
let depot_pen : @m.Pen[Depot] = @m.pen(@m.name("Depot"), c => {
  no: c.col("no", @m.int),
  level: c.mutable("level", @m.int),
  own: counted(c, "own"),
  at_now: counted(c, "now"),
  spots: c.derived("spots", @m.int),
  tags: c.derived("tags", @m.int),
})

///|
let depot : @m.Entity[Depot] = depot_pen.entity()

///|
/// For all parcels on whose label the same stands, whether they were labelled before or after it was put up.
struct Bay {
  site : @m.Field[Bay, Int64, @m.Fixed]
  tag : @m.Field[Bay, Int64, @m.Fixed]
  its : Counted[Bay]
  /// The tag of the one of the same site that comes after it. That may be itself, or not be there.
  next : @m.Field[Bay, Int64, @m.Fixed]
  /// How many come before it, and the tag of the last of them.
  before : @m.Field[Bay, Int64, @m.Derived]
  last_before : @m.Field[Bay, Int64?, @m.Derived]
  /// How many have the same two numbers, and how many have them the other way round.
  alike_ : @m.Field[Bay, Int64, @m.Derived]
  turned : @m.Field[Bay, Int64, @m.Derived]
}

///|
let bay_pen : @m.Pen[Bay] = @m.pen(
  @m.name("Bay"),
  c => {
    site: c.col("site", @m.int),
    tag: c.col("tag", @m.int),
    its: counted(c, "its"),
    next: c.col("next", @m.int),
    before: c.derived("before", @m.int),
    last_before: c.derived("last_before", @m.opt(@m.int)),
    alike_: c.derived("alike", @m.int),
    turned: c.derived("turned", @m.int),
  },
  // The one whose rows it is told by has them the other way round.
  keys=f => [@m.key([f.tag.col(), f.site.col()], or_refuse=taken)],
)

///|
let bay : @m.Entity[Bay] = bay_pen.entity()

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
  /// What stands on its label. Without a tag it is of no bay.
  site : @m.Field[Parcel, Int64, @m.Mutable]
  tag : @m.Field[Parcel, Int64?, @m.Mutable]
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
      site: c.mutable("site", @m.int),
      tag: c.mutable("tag", @m.opt(@m.int)),
      seen: c.kept("seen", @m.opt(@m.int), starts=None),
    }
  },
  keys=f => [@m.key([f.no.col()], or_refuse=taken)],
)

///|
let parcel : @m.Entity[Parcel] = parcel_pen.entity()

///|
/// It is in, and not dear.
fn is_cheap(x : @m.Raw[Parcel, @m.Plain]) -> @m.Expr[Parcel, @m.Plain, Bool] {
  x[parcel.f.phase].among([In]) & x[parcel.f.price].less(@m.lit(5L))
}

///|
/// The parcels of one depot with one label, as long as any of them is in and not dear. Nobody puts it up.
struct Spot {
  depot : @m.Field[Spot, @m.Id[Depot], @m.Link]
  site : @m.Field[Spot, Int64, @m.Fixed]
  tag : @m.Field[Spot, Int64, @m.Fixed]
  there : @m.Field[Spot, Int64, @m.Derived]
  /// Of all with this label, those included that are not in or are dear.
  every : @m.Field[Spot, Int64, @m.Derived]
  worth : @m.Field[Spot, Int64, @m.Derived]
  last : @m.Field[Spot, Int64?, @m.Derived]
  first_note : @m.Field[Spot, String?, @m.Derived]
}

///|
let spot : @m.Entity[Spot] = @m.projection(
  @m.name("Spot"),
  of=parcel,
  many="there",
  (g, there) => {
    depot: g.by_ref("depot_id", parcel.f.depot),
    site: g.by("site", parcel.f.site),
    tag: g.maybe_by("tag", parcel.f.tag),
    there,
    every: g.derived("every", @m.int),
    worth: g.derived("worth", @m.int),
    last: g.derived("last", @m.opt(@m.int)),
    first_note: g.derived("first_note", @m.opt(plain())),
  },
  where_=is_cheap,
)

///|
/// All parcels of one site, whatever they are.
struct Yard {
  site : @m.Field[Yard, Int64, @m.Fixed]
  there : @m.Field[Yard, Int64, @m.Derived]
  many : @m.Field[Yard, Int64, @m.Derived]
  last : @m.Field[Yard, Int64?, @m.Derived]
  /// How many spots there are at this site.
  spots : @m.Field[Yard, Int64, @m.Derived]
  /// How many bays: they are put up whether there is any parcel or not.
  bays : @m.Field[Yard, Int64, @m.Derived]
}

///|
let yard : @m.Entity[Yard] = @m.projection(
  @m.name("Yard"),
  of=parcel,
  many="there",
  (g, there) => {
    site: g.by("site", parcel.f.site),
    there,
    many: g.derived("many", @m.int),
    last: g.derived("last", @m.opt(@m.int)),
    spots: g.derived("spots", @m.int),
    bays: g.derived("bays", @m.int),
  },
)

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
  /// Another label is put on it.
  Labels
  /// What the level is of where it is now is written down.
  Looks
  Goes
  /// A new one is there.
  Comes
  /// Another like this one is there.
  Doubles
  /// The level of a depot is another.
  Lifts
  /// The bay with this label is put up, or taken down.
  Opens
  Shuts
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
    Labels => "labels"
    Looks => "looks"
    Goes => "goes"
    Comes => "comes"
    Doubles => "doubles"
    Lifts => "lifts"
    Opens => "opens"
    Shuts => "shuts"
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
  Labels,
  Looks,
  Goes,
  Comes,
  Doubles,
  Lifts,
  Opens,
  Shuts,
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
  site : @m.Field[Act, Int64, @m.Fixed]
  tag : @m.Field[Act, Int64?, @m.Fixed]
}

///|
let act_pen : @m.Pen[Act] = @m.pen(@m.name("Act"), c => {
  nth: c.col("nth", @m.int),
  what: c.col("what", @m.one_of(whats)),
  parcel: c.col("parcel", @m.int),
  depot: c.refers("depot_id", depot.name),
  who: c.refers("who_id", person.name),
  n: c.col("n", @m.int),
  makes: c.col("makes", @m.int),
  site: c.col("site", @m.int),
  tag: c.col("tag", @m.opt(@m.int)),
})

///|
let act : @m.Entity[Act] = act_pen.entity()

///|
struct Doing {
  /// Of each act what it does, the parcel, the number, the number of the one it makes, and the label: the tag is
  /// left out where there is none.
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
      act_pen.row(i.rows, [
        act.f.nth.to(nth.to_int64()),
        act.f.what.to(whats[one[0].to_int()]),
        act.f.parcel.to(one[1]),
        act.f.depot.to(depots[nth]),
        act.f.who.to(who[nth]),
        act.f.n.to(one[2]),
        act.f.makes.to(one[3]),
        act.f.site.to(one[4]),
        act.f.tag.to(one.get(5)),
      ])
    })
  },
)

///|
/// What can be asked for, and the rules that do it.
priv struct Ruled[I] {
  asked : @m.Interaction[I, Unit, @m.System]
  does : (I) -> Array[@m.Step[I]]
}

///|
fn[I] Ruled::wired(self : Ruled[I], w : @m.Wiring) -> Unit {
  w.when_asked(self.asked, (i, _) => (self.does)(i))
}

///|
/// At this place among those that this pen puts in order, if it does.
fn[E, H, V] at_place(
  pen : @m.Pen[E],
  place : Int32?,
  cases : @m.Cases[H, V],
) -> @m.Cases[H, V] {
  match place {
    Some(place) => pen.in_turn(place~, cases)
    None => cases
  }
}

///|
/// One after the other, as the acts say: so say all whose rows any of them changes.
fn[H] by_turn(
  place : Int32,
  e : @m.Event[H, Act],
  cases : @m.Cases[H, Act],
) -> @m.Cases[H, Act] {
  let by = [e[act.f.nth].first_least()]
  let cases = parcel_pen.in_turn(place~, by~, cases)
  let cases = bay_pen.in_turn(place~, by~, cases)
  let cases = depot_pen.in_turn(place~, by~, cases)
  person_pen.in_turn(place~, by~, cases)
}

///|
fn of_acts(w : @m.Wiring) -> Unit {
  w.on(act.born(), [
    @m.at(
      parcel,
      e => @m.by_key([parcel.f.no.matches(e[act.f.parcel])], missing=@m.skip()),
      (x, e) => {
        let is_ = (what : What) => e[act.f.what].among([what])
        let f = parcel.f
        by_turn(
          0,
          e,
          @m.when(is_(Counts), parcel_pen.apply(x.set(f.qty, e[act.f.n])))
          .when(is_(Costs), parcel_pen.apply(x.set(f.price, e[act.f.n])))
          .when(is_(Ranks), parcel_pen.apply(x.set(f.rank, e[act.f.n])))
          .when(
            is_(Notes),
            parcel_pen.apply(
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
            parcel_pen.apply(x.moves(f.phase, from=[In], to=Out)),
          )
          .when(
            is_(Turns),
            parcel_pen.apply(x.moves(f.phase, from=[Out], to=In)),
          )
          .when(
            is_(Moves),
            parcel_pen.apply(x.set(f.now, @m.some(e[act.f.depot].pointer()))),
          )
          .when(is_(Away), parcel_pen.apply(x.set(f.now, @m.none())))
          .when(
            is_(Labels),
            parcel_pen.apply(x.set(f.site, e[act.f.site]), more=[
              x.set(f.tag, e[act.f.tag]),
            ]),
          )
          .when(is_(Looks), parcel_pen.apply(x.set(f.seen, x[f.level])))
          .when(is_(Goes), parcel_pen.apply(x.remove()))
          .when(
            is_(Doubles),
            parcel_pen.apply(
              parcel_pen.born(a => {
                [
                  f.depot.from(a[f.depot]),
                  f.owner.from(a[f.owner]),
                  f.no.from(e[act.f.makes]),
                  f.qty.from(e[act.f.n]),
                  f.price.from(a[f.price]),
                  f.rank.from(a[f.rank]),
                  f.note.from(@m.lit("double").as_personal()),
                  f.phase.born(In),
                  f.site.from(a[f.site]),
                  f.tag.from(a[f.tag]),
                ]
              }),
            ),
          )
          .otherwise(@m.skip()),
        )
      },
    ),
    @m.at(
      bay,
      e => {
        @m.by_key(
          [
            bay.f.tag.matches(e[act.f.tag].or(@m.lit(0L))),
            bay.f.site.matches(e[act.f.site]),
          ],
          missing=@m.skip(),
        )
      },
      (x, e) => {
        by_turn(
          1,
          e,
          @m.when(e[act.f.what].among([Shuts]), bay_pen.apply(x.remove())).otherwise(
            @m.skip(),
          ),
        )
      },
    ),
    @m.at(depot, e => @m.by_id(e[act.f.depot]), (x, e) => {
      let f = parcel.f
      by_turn(
        2,
        e,
        @m.when(
          e[act.f.what].among([Comes]),
          depot_pen.apply(
            parcel_pen.born(_ => {
              [
                f.depot.from(x.id()),
                f.owner.from(e[act.f.who]),
                f.no.from(e[act.f.makes]),
                f.qty.from(e[act.f.n]),
                f.price.from(e[act.f.n]),
                f.rank.from(e[act.f.n]),
                f.note.from(@m.lit("new").as_personal()),
                f.phase.born(In),
                f.site.from(e[act.f.site]),
                f.tag.from(e[act.f.tag]),
              ]
            }),
          ),
        )
        .when(
          e[act.f.what].among([Lifts]),
          depot_pen.apply(x.set(depot.f.level, e[act.f.n])),
        )
        .when(
          e[act.f.what].among([Opens]),
          depot_pen.apply(
            bay_pen.born(_ => {
              [
                bay.f.site.from(e[act.f.site]),
                bay.f.tag.from(e[act.f.tag].or(@m.lit(0L))),
                bay.f.next.from(e[act.f.n]),
              ]
            }),
          ),
        )
        .otherwise(@m.skip()),
      )
    }),
    @m.at(person, e => @m.by_id(e[act.f.who]), (x, e) => {
      by_turn(
        3,
        e,
        @m.when(
          e[act.f.what].among([Leaves]) & x[person.f.presence].among([Here]),
          person_pen.apply(x.moves(person.f.presence, from=[Here], to=Left)),
        ).otherwise(@m.skip()),
      )
    }),
  ])
  // What has gone out is changed once more, in the layer after.
  w.on(parcel.f.phase.enters(Out), [
    @m.at(parcel, _ => @m.own_row(), (x, _) => {
      @m.always(
        parcel_pen.apply(x.set(parcel.f.qty, x[parcel.f.qty] + @m.lit(1L))),
      )
    }),
  ])
}

///|
fn[E, K : @m.Belongs] of_these(
  w : @m.Wiring,
  into : Counted[E],
  by : @m.Field[Parcel, @m.Id[E], K],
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
  let qty = (x : @m.Raw[Parcel, @m.Plain]) => x[f.qty]
  w.compute(into.cheap, @m.sum(parcel, by~, value=qty, where_=is_cheap))
  w.compute(
    into.last_cheap,
    @m.latest(parcel, by~, value=qty, order~, where_=is_cheap),
  )
}

///|
fn of_depots(w : @m.Wiring) -> Unit {
  let f = parcel.f
  of_these(w, depot.f.own, f.depot)
  of_these(w, depot.f.at_now, f.now.maybe_pointed())
  of_these(
    w,
    bay.f.its,
    @m.alike(f.site.is_in(bay.f.site), more=[f.tag.maybe_is_in(bay.f.tag)]),
  )
  let b = bay.f
  let by = @m.alike(b.site.is_in(b.site), more=[b.next.is_in(b.tag)])
  w.compute(b.before, @m.count(bay, by~))
  w.compute(
    b.alike_,
    @m.count(bay, by=@m.alike(b.site.is_in(b.site), more=[b.tag.is_in(b.tag)])),
  )
  w.compute(
    b.turned,
    @m.count(bay, by=@m.alike(b.site.is_in(b.tag), more=[b.tag.is_in(b.site)])),
  )
  w.compute(
    b.last_before,
    @m.latest(bay, by~, value=x => x[b.tag], order=x => x[b.tag]),
  )
  w.compute(f.level, @m.lookup(f.now.maybe_now_then(depot.f.level)))
  let s = spot.f
  let in_ = (x : @m.Raw[Parcel, @m.Plain]) => x[f.phase].among([In])
  let by = @m.alike(f.depot.is_in(s.depot), more=[
    f.site.is_in(s.site),
    f.tag.maybe_is_in(s.tag),
  ])
  w.compute(s.every, @m.count(parcel, by~))
  w.compute(
    s.worth,
    @m.sum(parcel, by~, value=x => x[f.price].times(x[f.qty]), where_=in_),
  )
  w.compute(
    s.last,
    @m.latest(
      parcel,
      by~,
      value=x => x[f.price],
      order=x => x[f.rank],
      where_=in_,
    ),
  )
  w.compute(
    s.first_note,
    @m.earliest(
      parcel,
      by~,
      value=x => x[f.note].or_erased(@m.lit("")),
      order=x => x[f.rank],
      where_=in_,
    ),
  )
  let y = yard.f
  let by = @m.alike(f.site.is_in(y.site))
  w.compute(y.many, @m.count(parcel, by~, where_=in_))
  w.compute(
    y.last,
    @m.latest(
      parcel,
      by~,
      value=x => x[f.price],
      order=x => x[f.rank],
      where_=in_,
    ),
  )
  w.compute(y.spots, @m.count(spot, by=@m.alike(s.site.is_in(y.site))))
  w.compute(y.bays, @m.count(bay, by=@m.alike(bay.f.site.is_in(y.site))))
  w.compute(depot.f.spots, @m.count(spot, by=s.depot))
  w.compute(depot.f.tags, @m.sum(spot, by=s.depot, value=x => x[s.tag]))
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
  bay.part(),
  parcel.part(),
  spot.part(),
  yard.part(),
  act.part(),
  doing.part(),
  levels.part(),
]

///|
let depots : @m.Module = @m.module_("depots", parts, wires=w => {
  of_acts(w)
  of_depots(w)
})
