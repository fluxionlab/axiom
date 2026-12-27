// A bar and what belongs to it, each with a pen of its own, so that two rules can meet in every kind of thing: a cell, a
// key, a number, a total, a row that comes into a set, and whether somebody still counts.

///|
enum Stay {
  Here
  Regular
  Left
}

///|
impl @m.Choice for Stay with fn text(self) {
  match self {
    Here => "here"
    Regular => "regular"
    Left => "left"
  }
}

///|
impl @m.State for Stay with fn next(self) {
  match self {
    Here => [Regular, Left]
    Regular => [Left]
    Left => []
  }
}

///|
let gone : @m.Refusal = @m.refusal("gone")

///|
let taken : @m.Refusal = @m.refusal("taken")

///|
struct Bar {
  n : @m.Field[Bar, Int64, @m.Mutable]
  /// How much its pints come to.
  drunk : @m.Field[Bar, Int64, @m.Derived]
  /// How many of its guests still count.
  counted : @m.Field[Bar, Int64, @m.Derived]
}

///|
let bar_pen : @m.Pen[Bar] = @m.pen(@m.name("Bar"), c => {
  n: c.mutable("n", @m.int),
  drunk: c.derived("drunk", @m.int),
  counted: c.derived("counted", @m.int),
})

///|
let bar : @m.Entity[Bar] = bar_pen.entity()

///|
struct Guest {
  bar : @m.Field[Guest, @m.Id[Bar], @m.Link]
  stay : @m.Field[Guest, Stay, @m.Staged]
}

///|
let guest_pen : @m.Pen[Guest] = @m.pen(@m.name("Guest"), c => {
  bar: c.refers("bar_id", bar.name),
  stay: c.state("stay", all=[Here, Regular, Left], born=[Here]),
})

///|
let guest : @m.Entity[Guest] = guest_pen.entity()

///|
let guests : @m.Who[Guest] = @m.callers("guest", of=guest, live=me => {
  [(me[guest.f.stay].among([Here, Regular]), gone)]
})

///|
struct Pint {
  bar : @m.Field[Pint, @m.Id[Bar], @m.Link]
  guest : @m.Field[Pint, @m.Id[Guest], @m.Link]
  n : @m.Field[Pint, Int64, @m.Fixed]
  seen : @m.Field[Pint, Int64, @m.Mutable]
}

///|
let pint_pen : @m.Pen[Pint] = @m.pen(@m.name("Pint"), c => {
  bar: c.refers("bar_id", bar.name),
  guest: c.refers("guest_id", guest.name),
  n: c.col("n", @m.int),
  seen: c.mutable("seen", @m.int),
})

///|
let pint : @m.Entity[Pint] = pint_pen.entity()

///|
/// Numbered as they come, each bar by itself.
struct Round {
  bar : @m.Field[Round, @m.Id[Bar], @m.Link]
  no : @m.Field[Round, Int64, @m.Stamped]
  n : @m.Field[Round, Int64, @m.Fixed]
}

///|
let round_pen : @m.Pen[Round] = @m.pen(@m.name("Round"), c => {
  let bar = c.refers("bar_id", bar.name)
  { bar, no: c.sequence("no", within=[bar.col()]), n: c.col("n", @m.int), }
})

///|
let round : @m.Entity[Round] = round_pen.entity()

///|
/// Of each number of a bar, that there are any pints with it. Nobody writes it.
struct Size {
  bar : @m.Field[Size, @m.Id[Bar], @m.Link]
  n : @m.Field[Size, Int64, @m.Fixed]
  many : @m.Field[Size, Int64, @m.Derived]
}

///|
let size : @m.Entity[Size] = @m.projection(
  @m.name("Size"),
  of=pint,
  many="many",
  (g, many) => {
    bar: g.by_ref("bar_id", pint.f.bar),
    n: g.by("n", pint.f.n),
    many,
  },
)

///|
/// That there are any guests in a bar, and how much its pints come to.
struct Crowd {
  bar : @m.Field[Crowd, @m.Id[Bar], @m.Link]
  many : @m.Field[Crowd, Int64, @m.Derived]
  drunk : @m.Field[Crowd, Int64, @m.Derived]
}

///|
let crowd : @m.Entity[Crowd] = @m.projection(
  @m.name("Crowd"),
  of=guest,
  many="many",
  (g, many) => {
    bar: g.by_ref("bar_id", guest.f.bar),
    many,
    drunk: g.derived("drunk", @m.int),
  },
)

///|
/// That there are any who still count. Which rows count is told by those rows alone: what stands in another, or is
/// computed, cannot be asked there. So nobody but whoever writes a guest has a say in whether there is such a row.
struct Party {
  bar : @m.Field[Party, @m.Id[Bar], @m.Link]
  many : @m.Field[Party, Int64, @m.Derived]
}

///|
let party : @m.Entity[Party] = @m.projection(
  @m.name("Party"),
  of=guest,
  many="many",
  (g, many) => { bar: g.by_ref("bar_id", guest.f.bar), many, },
  where_=x => guests.is_live(x.id()),
)

///|
struct Stool {
  bar : @m.Field[Stool, @m.Id[Bar], @m.Link]
  place : @m.Field[Stool, Int64, @m.Fixed]
  n : @m.Field[Stool, Int64, @m.Fixed]
}

///|
let stool_pen : @m.Pen[Stool] = @m.pen(
  @m.name("Stool"),
  c => {
    bar: c.refers("bar_id", bar.name),
    place: c.col("place", @m.int),
    n: c.col("n", @m.int),
  },
  keys=c => [@m.key([c.bar.col(), c.place.col()], or_refuse=taken)],
)

///|
let stool : @m.Entity[Stool] = stool_pen.entity()

///|
/// It is there, and none of the rules has anything to do with it.
struct Lamp {
  n : @m.Field[Lamp, Int64, @m.Fixed]
}

///|
let lamp_pen : @m.Pen[Lamp] = @m.pen(@m.name("Lamp"), c => {
  n: c.col("n", @m.int),
})

///|
let lamp : @m.Entity[Lamp] = lamp_pen.entity()

///|
struct Go {
  bar : @m.Field[Go, @m.Id[Bar], @m.Found]
  guest : @m.Field[Go, @m.Id[Guest], @m.Found]
}

///|
let go : @m.Interaction[Go, Unit, @m.System] = @m.interaction(
  "Go",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let why = "for these examples"
    {
      bar: i.arg_row("bar_id", bar.name, missing=gone, on_its_own=why),
      guest: i.arg_row("guest_id", guest.name, missing=gone, on_its_own=why),
    }
  },
)

///|
#derive(Eq, Debug)
enum Owner {
  OfBar
  OfGuest
  OfPint
  OfRound
  OfStool
  OfLamp
}

///|
let owners : Array[Owner] = [OfBar, OfGuest, OfPint, OfRound, OfStool, OfLamp]

///|
fn Owner::name(self : Owner) -> String {
  match self {
    OfBar => "Bar"
    OfGuest => "Guest"
    OfPint => "Pint"
    OfRound => "Round"
    OfStool => "Stool"
    OfLamp => "Lamp"
  }
}

///|
/// The places that these pens give it.
type Turns = Array[(Owner, Int32)]

///|
fn[H] in_turn(cases : @m.Cases[H, Go], turns : Turns) -> @m.Cases[H, Go] {
  let mut out = cases
  for turn in turns {
    let place = turn.1
    out = match turn.0 {
      OfBar => bar_pen.in_turn(out, place~)
      OfGuest => guest_pen.in_turn(out, place~)
      OfPint => pint_pen.in_turn(out, place~)
      OfRound => round_pen.in_turn(out, place~)
      OfStool => stool_pen.in_turn(out, place~)
      OfLamp => lamp_pen.in_turn(out, place~)
    }
  }
  out
}

///|
/// In what the two rules meet, and what is told of it when all is done.
struct Meeting {
  name : String
  /// Whose pens have a say there.
  say : Array[Owner]
  rules : (Go, Turns, Turns) -> Array[@m.Step[Go]]
  tells : async (@trial.Trial, @m.Id[Bar]) -> String
}

///|
fn at_bar(
  i : Go,
  turns : Turns,
  cases : (@m.Host[Bar, Go], @m.Event[Bar, Go]) -> @m.Cases[Bar, Go],
) -> @m.Step[Go] {
  @m.at(bar, e => @m.by_id(e[i.bar]), (b, e) => in_turn(cases(b, e), turns))
}

///|
fn at_guest(
  i : Go,
  turns : Turns,
  cases : (@m.Host[Guest, Go], @m.Event[Guest, Go]) -> @m.Cases[Guest, Go],
) -> @m.Step[Go] {
  @m.at(guest, e => @m.by_id(e[i.guest]), (g, e) => in_turn(cases(g, e), turns))
}

///|
fn[H] a_pint(
  of : @m.Expr[H, Go, @m.Id[Bar]],
  whose : @m.Expr[H, Go, @m.Id[Guest]],
  n : Int64,
) -> @m.Then[H, Go] {
  pint_pen.births(_ => {
    [
      pint.f.bar.from(of),
      pint.f.guest.from(whose),
      pint.f.n.from(@m.lit(n)),
      pint.f.seen.from(@m.lit(0L)),
    ]
  })
}
