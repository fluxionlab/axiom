// The books on two shelves: every way in which a rule finds the row it is about, picks the rows of a
// set and takes its values, as data, so that they can be made up at random. An interaction names the
// first shelf, and two books, and the rules are what it causes.

///|
struct Shelf {
  nr : @m.Field[Shelf, Int64, @m.Fixed]
  most : @m.Field[Shelf, Int64, @m.Mutable]
  sum : @m.Field[Shelf, Int64, @m.Derived]
  held : @m.Field[Shelf, Int64, @m.Derived]
  last : @m.Field[Shelf, Int64?, @m.Derived]
  first : @m.Field[Shelf, Int64?, @m.Derived]
}

///|
let shelf : @m.Entity[Shelf] = @m.entity(@m.name("Shelf"), c => {
  nr: c.col("nr", @m.int),
  most: c.mutable("most", @m.int),
  sum: c.derived("sum", @m.int),
  held: c.derived("held", @m.int),
  last: c.derived("last", @m.opt(@m.int)),
  first: c.derived("first", @m.opt(@m.int)),
})

///|
struct Book {
  shelf : @m.Field[Book, @m.Id[Shelf], @m.Link]
  next : @m.Field[Book, @m.Id[Book]?, @m.Link]
  k : @m.Field[Book, Int64, @m.Fixed]
  n : @m.Field[Book, Int64, @m.Mutable]
  m : @m.Field[Book, Int64, @m.Mutable]
  lim : @m.Field[Book, Int64, @m.Derived]
  st : @m.Field[Book, St, @m.Staged]
}

///|
let book_name : @m.Name[Book] = @m.name("Book")

///|
let book : @m.Entity[Book] = @m.entity(
  book_name,
  c => {
    shelf: c.refers("shelf_id", shelf.name),
    next: c.refers_opt("next_id", book_name),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
    m: c.mutable("m", @m.int),
    lim: c.derived("lim", @m.int),
    st: c.state("st", all=all_st, born=[P]),
  },
  keys=c => [@m.key([c.shelf.col(), c.k.col()], or_refuse=no)],
)

///|
struct Tidy {
  here : @m.Field[Tidy, @m.Id[Shelf], @m.Found]
  one : @m.Field[Tidy, @m.Id[Book], @m.Found]
  two : @m.Field[Tidy, @m.Id[Book], @m.Found]
  by : @m.Field[Tidy, Int64, @m.Told]
  edit : @m.Field[Tidy, @m.Edit[Int64], @m.Told]
}

///|
/// Whoever sorts them has a shelf himself: the second one.
let tidier : @m.Who[Shelf] = @m.callers(
  "tidier",
  of=shelf,
  never_stops="for this example",
)

///|
let tidy : @m.Interaction[Tidy, Unit, Shelf] = @m.interaction(
  "SortBooks",
  who=tidier,
  outcome=@m.done(),
  i => {
    let why = "for this example"
    {
      here: i.arg_row("here", shelf.name, missing=no, on_its_own=why),
      one: i.arg_row("one", book.name, missing=no, on_its_own=why),
      two: i.arg_row("two", book.name, missing=no, on_its_own=why),
      by: i.arg("by", @m.int),
      edit: i.arg("edit", @m.edit(@m.int)),
    }
  },
)

///|
/// What the interaction names, and who calls.
priv struct Asked_ {
  here : @m.Field[Tidy, @m.Id[Shelf], @m.Found]
  one : @m.Field[Tidy, @m.Id[Book], @m.Found]
  two : @m.Field[Tidy, @m.Id[Book], @m.Found]
  by : @m.Field[Tidy, Int64, @m.Told]
  edit : @m.Field[Tidy, @m.Edit[Int64], @m.Told]
  me : @m.Me[Tidy, Shelf]
}

///|
/// What is asked of what the interaction names.
#derive(Eq, Debug)
priv enum Q {
  /// The first shelf has at least so much.
  MostIs(Int64)
  /// The first book has less than that.
  OneHas(Int64)
  /// The number that is told is at least that.
  ByIs(Int64)
  /// The shelf of the one who calls has at least so much.
  MineIs(Int64)
}

///|
/// WhichBook book.
#derive(Eq, Debug)
priv enum WhichBook {
  One
  Two
  /// The first where this holds, and else the second.
  Either(Q)
}

///|
/// WhichBook shelf.
#derive(Eq, Debug)
priv enum AtShelf {
  Here
  Of(WhichBook)
}

///|
/// The number of a book that is looked for.
#derive(Eq, Debug)
priv enum Num {
  Nr(Int64)
  /// What the first shelf has, or the first book: another may have changed it by then.
  AsMost
  AsOne
}

///|
#derive(Eq, Debug)
priv enum Asks_ {
  Any_
  NIs(Int64)
  MIs(Int64)
  Free
  /// Less than the shelf has, told by the shelf or by the column that is looked up there.
  KUnder
  KUnderLim
  Told(Q)
  SumIs(Int64)
  HeldIs(Int64)
  LastIs(Int64)
  /// Whether the shelf still counts, with fewer than so many held.
  Open_(AtShelf, Int64)
  /// A condition with a name, of the book or of its shelf.
  Small
  Roomy
  /// The rule has made it just now.
  JustMade
  /// The application judges itself: the number, or the total of the shelf, is less than what is told.
  Judged_(Bool)
}

///|
#derive(Eq, Debug)
priv enum Val {
  Is_(Int64)
  ByIt
  KOf
  OtherOne
  MostOf
  SumOf
  LastOf
  FirstOf
  LimOf
  Add_(Int64)
  /// The number of the first book, or of the first shelf.
  NOfOne
  MostOfHere
  /// One where this holds, and else its own number.
  If_(Q)
}

///|
/// What becomes of a book. `edit`: the second number is what the payload says, where it says one.
#derive(Debug)
priv struct Deed_ {
  n : Val?
  m : Val?
  edit : Bool
  move_ : Int32
}

///|
#derive(Debug)
priv enum Row_order {
  ByNumber(Bool)
  /// By the number that rules change, and then by the one that stays.
  ByN(Bool)
  AnyOrder
}

///|
/// A new book: on the shelf of its host as it is afterwards, or on this one; with the number its host
/// has afterwards, or with this; and whether it leads to the first book.
#derive(Debug)
priv struct New_book {
  on : AtShelf?
  n : Val?
  next : Bool
}

///|
#derive(Debug)
priv enum Finds {
  The(WhichBook)
  /// The one it leads to, and whether there has to be one.
  Next(WhichBook, Bool)
  With(AtShelf, Num, Bool)
  /// The one with this number, or a new one that is given this.
  Sure(AtShelf, Num, Val)
  All_(AtShelf, Row_order, Int32?, Bool)
  /// The shelf is told a number.
  Shelf_(AtShelf, Val)
}

///|
#derive(Debug)
priv struct OnShelf {
  finds : Finds
  asks : Asks_
  deed : Deed_
  new_ : New_book?
  place : Int32?
}

///|
type BH = @m.Host[Book, Tidy]

///|
/// Which books a rule is about that a book causes by having been taken.
#derive(Debug)
priv enum Finds_then {
  /// The one with the next number, on the same shelf.
  NextNumber
  /// The one it leads to.
  Led
  /// Those of the shelf with less than it has.
  Lesser(Row_order)
  /// Itself.
  Itself
}

///|
/// What becomes of them: they are dropped, get as much more as it has, are told the total, or another
/// is made that has as much.
#derive(Debug)
priv enum Does_then {
  Drop
  AddIts
  /// What it had when it had been taken, whatever it has by now.
  TellWas
  TellSum
  Another
}

///|
let shelf_shut : @m.Refusal = @m.refusal("shelf_shut", status=403)

///|
fn librarian(held : Int64) -> @m.Who[Shelf] {
  @m.callers("librarian", of=shelf, live=me => {
    [(me[shelf.f.most].at_least(@m.lit(1L)), shelf_shut)]
  }).only(
    "with_few",
    me => me[shelf.f.held].less(@m.lit(held)),
    or_refuse=shelf_shut,
  )
}

///|
let small_book : @m.Condition[Book] = @m.condition("small", of=book, x => {
  x[book.f.n].less(@m.lit(2L))
})

///|
let roomy_shelf : @m.Condition[Shelf] = @m.condition("roomy", of=shelf, x => {
  x[shelf.f.most].at_least(@m.lit(2L))
})

///|
fn[H] Q::ex(
  self : Q,
  i : Asked_,
  e : @m.Event[H, Tidy],
) -> @m.Expr[H, Tidy, Bool] {
  match self {
    MostIs(n) => e[i.here.then(shelf.f.most)].at_least(@m.lit(n))
    OneHas(n) => e[i.one.then(book.f.n)].less(@m.lit(n))
    ByIs(n) => e[i.by].at_least(@m.lit(n))
    MineIs(n) => i.me[shelf.f.most].at_least(@m.lit(n))
  }
}

///|
fn[H] WhichBook::ex(
  self : WhichBook,
  i : Asked_,
  e : @m.Event[H, Tidy],
) -> @m.Expr[H, Tidy, @m.Id[Book]] {
  match self {
    One => e[i.one]
    Two => e[i.two]
    Either(q) => @m.choose(q.ex(i, e), e[i.one], e[i.two])
  }
}

///|
fn[H] AtShelf::ex(
  self : AtShelf,
  i : Asked_,
  e : @m.Event[H, Tidy],
) -> @m.Expr[H, Tidy, @m.Id[Shelf]] {
  let f = book.f
  match self {
    Here => e[i.here]
    Of(One) => e[i.one.then(f.shelf)]
    Of(Two) => e[i.two.then(f.shelf)]
    Of(Either(q)) =>
      @m.choose(q.ex(i, e), e[i.one.then(f.shelf)], e[i.two.then(f.shelf)])
  }
}

///|
fn[H] Num::ex(
  self : Num,
  i : Asked_,
  e : @m.Event[H, Tidy],
) -> @m.Expr[H, Tidy, Int64] {
  match self {
    Nr(k) => @m.lit(k)
    AsMost => e[i.here.then(shelf.f.most)]
    AsOne => e[i.one.then(book.f.n)]
  }
}

///|
/// The same where there is no row to go by yet, or one of another kind.
fn[H] Val::told(
  self : Val,
  i : Asked_,
  e : @m.Event[H, Tidy],
) -> @m.Expr[H, Tidy, Int64] {
  match self {
    Is_(n) => @m.lit(n)
    NOfOne => e[i.one.then(book.f.n)]
    MostOfHere => e[i.here.then(shelf.f.most)]
    If_(q) => @m.choose(q.ex(i, e), @m.lit(1L), @m.lit(3L))
    _ => e[i.by]
  }
}

///|
fn Val::ex(
  self : Val,
  i : Asked_,
  x : BH,
  e : @m.Event[Book, Tidy],
  mine : @m.Field[Book, Int64, @m.Mutable],
  other : @m.Field[Book, Int64, @m.Mutable],
) -> @m.Expr[Book, Tidy, Int64] {
  let f = book.f
  match self {
    KOf => x[f.k]
    OtherOne => x[other]
    MostOf => x[f.shelf.then(shelf.f.most)]
    SumOf => x[f.shelf.then(shelf.f.sum)]
    LastOf => x[f.shelf.then(shelf.f.last)].or(@m.lit(0L))
    FirstOf => x[f.shelf.then(shelf.f.first)].or(@m.lit(0L))
    LimOf => x[f.lim]
    Add_(n) => x[mine] + @m.lit(n)
    If_(q) => @m.choose(q.ex(i, e), @m.lit(1L), x[f.k])
    _ => self.told(i, e)
  }
}

///|
fn Asks_::ex(
  self : Asks_,
  i : Asked_,
  x : BH,
  e : @m.Event[Book, Tidy],
) -> @m.Expr[Book, Tidy, Bool] {
  let f = book.f
  match self {
    Any_ => @m.lit(true)
    NIs(n) => x[f.n].less(@m.lit(n))
    MIs(n) => x[f.m].less(@m.lit(n))
    Free => x[f.st].among([P])
    KUnder => x[f.k].less(e[i.here.then(shelf.f.most)])
    KUnderLim => x[f.k].less(x[f.lim])
    Told(q) => q.ex(i, e)
    SumIs(n) => x[f.shelf.then(shelf.f.sum)].less(@m.lit(n))
    HeldIs(n) => x[f.shelf.then(shelf.f.held)].less(@m.lit(n))
    LastIs(n) => x[f.shelf.then(shelf.f.last)].or(@m.lit(0L)).less(@m.lit(n))
    Open_(on, n) => librarian(n).is_live(on.ex(i, e))
    Small => x.holds(small_book)
    Roomy => x.holds_at(f.shelf, roomy_shelf)
    JustMade => x.newborn()
    Judged_(_) => @m.lit(true)
  }
}

///|
/// What a set can ask itself: nothing that is computed, and nothing of another row but by the cause.
fn Asks_::by_set(self : Asks_) -> Bool {
  !(self
  is (KUnderLim
  | SumIs(_)
  | HeldIs(_)
  | LastIs(_)
  | Roomy
  | JustMade
  | Judged_(_)))
}

///|
fn Asks_::raw(
  self : Asks_,
  i : Asked_,
  x : @m.Raw[Book, Tidy],
  e : @m.Event[Book, Tidy],
) -> @m.Expr[Book, Tidy, Bool] {
  let f = book.f
  match self {
    NIs(n) => x[f.n].less(@m.lit(n))
    MIs(n) => x[f.m].less(@m.lit(n))
    Free => x[f.st].among([P])
    KUnder => x[f.k].less(e[i.here.then(shelf.f.most)])
    Told(q) => q.ex(i, e)
    Open_(on, n) => librarian(n).is_live(on.ex(i, e))
    Small => x.holds(small_book)
    _ => @m.lit(true)
  }
}

///|
fn OnShelf::then(
  self : OnShelf,
  i : Asked_,
  x : BH,
  e : @m.Event[Book, Tidy],
  nth : Int32,
) -> @m.Then[Book, Tidy] {
  let f = book.f
  let all = []
  match self.deed.move_ {
    1 => all.push(x.moves(f.st, from=[P], to=H, or_refuse=no))
    2 => all.push(x.moves(f.st, from=[P, H], to=D, or_refuse=no))
    _ => ()
  }
  if self.deed.n is Some(v) {
    all.push(x.set(f.n, v.ex(i, x, e, f.n, f.m)))
  }
  if self.deed.edit {
    all.push(x.set_if_given(f.m, e[i.edit]))
  } else if self.deed.m is Some(v) {
    all.push(x.set(f.m, v.ex(i, x, e, f.m, f.n)))
  }
  if self.new_ is Some(new) {
    all.push(
      @m.born(book, after => {
        [
          f.shelf.from(
            match new.on {
              Some(on) => on.ex(i, e)
              None => after[f.shelf]
            },
          ),
          f.next.from(if new.next { @m.some(e[i.one]) } else { @m.none() }),
          f.k.from(@m.lit(20L + nth.to_int64())),
          f.n.from(
            match new.n {
              Some(v) => v.told(i, e)
              None => after[f.n]
            },
          ),
          f.m.from(@m.lit(0L)),
          f.st.born(P),
        ]
      }),
    )
  }
  @m.apply(all[0], more=all[1:].to_owned())
}

///|
/// `set`: what a set can ask itself it does, and it is not left to the arm.
fn OnShelf::step(
  self : OnShelf,
  i : Asked_,
  nth : Int32,
  set : Bool,
) -> @m.Step[Tidy] {
  let f = book.f
  let set = self.finds is All_(_, _, _, _) && set && self.asks.by_set()
  let cases = (x : BH, e : @m.Event[Book, Tidy]) => {
    let skip = @m.skip(why="it does not hold")
    if set || self.asks is Any_ {
      @m.always(self.then(i, x, e, nth))
    } else if self.asks is Judged_(total) {
      let less = (a : Int64, b : Int64) => a < b
      let then = self.then(i, x, e, nth)
      if total {
        let sum = f.shelf.then(shelf.f.sum)
        @m.when_judged("less", sum, i.by, less, then).otherwise(skip)
      } else {
        @m.when_judged("less", f.n, i.by, less, then).otherwise(skip)
      }
    } else {
      @m.when(self.asks.ex(i, x, e), self.then(i, x, e, nth)).otherwise(skip)
    }
  }
  let key = (on : AtShelf, num : Num, e : @m.Event[Book, Tidy]) => {
    [f.shelf.matches(on.ex(i, e)), f.k.matches(num.ex(i, e))]
  }
  let none = (must : Bool) => {
    if must {
      @m.refuse(no)
    } else {
      @m.skip(why="there is none")
    }
  }
  let step = match self.finds {
    The(which) => @m.at(book, e => @m.by_id(which.ex(i, e)), cases)
    Next(which, must) =>
      @m.at(
        book,
        e => {
          let next = match which {
            Two => e[i.two.then(f.next)]
            _ => e[i.one.then(f.next)]
          }
          let next = if which is Either(q) {
            @m.choose(q.ex(i, e), next, e[i.two.then(f.next)])
          } else {
            next
          }
          @m.by_maybe(next, none=none(must))
        },
        cases,
      )
    With(on, num, must) =>
      @m.at(book, e => @m.by_key(key(on, num, e), missing=none(must)), cases)
    Sure(on, num, n) =>
      @m.at(
        book,
        e => {
          @m.or_born(key(on, num, e), [
            f.next.from(@m.none()),
            f.n.from(n.told(i, e)),
            f.m.from(@m.lit(0L)),
            f.st.born(P),
          ])
        },
        cases,
      )
    All_(on, order, take, old) =>
      @m.each(
        book,
        within=f.shelf,
        of=e => on.ex(i, e),
        where_=(x, e) => if set { self.asks.raw(i, x, e) } else { @m.lit(true) },
        order_by=match order {
          ByNumber(up) => [if up { f.k.rising() } else { f.k.falling() }]
          ByN(up) =>
            [if up { f.n.rising() } else { f.n.falling() }, f.k.rising()]
          AnyOrder => []
        },
        any_order?=if order is AnyOrder {
          Some("each on its own")
        } else {
          None
        },
        rows=if old { @m.OnlyOld } else { @m.WithNew },
        take?,
        cases,
      )
    Shelf_(on, v) =>
      @m.at(shelf, e => @m.by_id(on.ex(i, e)), (x, e) => {
        @m.always(
          @m.apply(
            x.set(
              shelf.f.most,
              match v {
                SumOf => x[shelf.f.sum]
                LastOf => x[shelf.f.last].or(@m.lit(0L))
                FirstOf => x[shelf.f.first].or(@m.lit(0L))
                Add_(n) => x[shelf.f.most] + @m.lit(n)
                _ => v.told(i, e)
              },
            ),
          ),
        )
      })
  }
  match self.place {
    Some(place) => step.in_turn(place~, by=(_ : @m.Event[Book, Tidy]) => [])
    None => step
  }
}

///|
fn then_step(finds : Finds_then, does : Does_then) -> @m.Step[Book] {
  let f = book.f
  let cases = (x : @m.Host[Book, Book], e : @m.Event[Book, Book]) => {
    match does {
      Drop =>
        @m.when(
          x[f.st].among([P, H]),
          @m.apply(x.moves(f.st, from=[P, H], to=D, or_refuse=no)),
        ).otherwise(@m.skip(why="it is dropped"))
      AddIts => @m.always(@m.apply(x.set(f.n, x[f.n] + e[f.n])))
      TellWas => @m.always(@m.apply(x.set(f.m, e.was(f.n))))
      TellSum => @m.always(@m.apply(x.set(f.m, x[f.shelf.then(shelf.f.sum)])))
      Another =>
        @m.always(
          @m.apply(
            @m.born(book, _ => {
              [
                f.shelf.from(x[f.shelf]),
                f.next.from(@m.some(e.id())),
                f.k.from(x[f.k] + @m.lit(100L)),
                f.n.from(e[f.n]),
                f.m.from(@m.lit(0L)),
                f.st.born(P),
              ]
            }),
          ),
        )
    }
  }
  match finds {
    NextNumber =>
      @m.at(
        book,
        e => {
          @m.by_key(
            [f.shelf.matches(e[f.shelf]), f.k.matches(e[f.k] + @m.lit(1L))],
            missing=@m.skip(why="it is the last"),
          )
        },
        cases,
      )
    Led =>
      @m.at(
        book,
        e => @m.by_maybe(e[f.next], none=@m.skip(why="it leads nowhere")),
        cases,
      )
    Lesser(order) =>
      @m.each(
        book,
        within=f.shelf,
        of=e => e[f.shelf],
        where_=(x, e) => x[f.n].less(e[f.n]),
        order_by=match order {
          ByN(up) =>
            [if up { f.n.rising() } else { f.n.falling() }, f.k.rising()]
          ByNumber(false) => [f.k.falling()]
          _ => [f.k.rising()]
        },
        cases,
      )
    Itself => @m.at(book, _ => @m.own_row(), cases)
  }
}

///|
/// The rules, and what comes of a book having been made, taken or dropped: the shelf counts it, a book
/// that is taken gets ten more, and the one that a dropped one leads to a hundred; and then `after`,
/// for each that is taken, in the order they stand in.
fn shelves_module(
  ones : Array[OnShelf],
  after : (Finds_then, Does_then)?,
  set~ : Bool,
  few~ : Bool,
) -> @m.Module {
  let f = book.f
  @m.module_("shelves", [shelf.part(), book.part(), tidy.part()], wires=w => {
    let counted = (x : @m.Raw[Book, @m.Plain]) => {
      x[f.st].among(if few { [H] } else { [P, H] })
    }
    w.compute(shelf.f.sum, @m.sum(book, by=f.shelf, value=f.n, where_=counted))
    w.compute(
      shelf.f.held,
      @m.count(book, by=f.shelf, where_=x => x[f.st].among([H])),
    )
    w.compute(
      shelf.f.last,
      @m.latest(
        book,
        by=f.shelf,
        value=x => x[f.n],
        order=x => x[f.k],
        where_=counted,
      ),
    )
    w.compute(
      shelf.f.first,
      @m.earliest(
        book,
        by=f.shelf,
        value=x => x[f.n],
        order=x => x[f.k],
        where_=counted,
      ),
    )
    w.compute(f.lim, @m.lookup(f.shelf.then(shelf.f.most)))
    let count = (n : Int64) => {
      @m.at(shelf, e => @m.by_id(e[f.shelf]), (x, _) => {
        @m.always(@m.apply(x.set(shelf.f.most, x[shelf.f.most] + @m.lit(n))))
      })
    }
    let more = (at : @m.Field[Book, Int64, @m.Mutable], n : Int64) => {
      (x : @m.Host[Book, Book], _ : @m.Event[Book, Book]) => {
        @m.always(@m.apply(x.set(at, x[at] + @m.lit(n))))
      }
    }
    let in_turn = (step : @m.Step[Book], place : Int32) => {
      step.in_turn(place~, by=(e : @m.Event[Book, Book]) => {
        [e[f.shelf.then(shelf.f.nr)].first_least(), e[f.k].first_least()]
      })
    }
    let taken = [
      in_turn(count(10_000L), 0),
      in_turn(@m.at(book, _ => @m.own_row(), more(f.m, 10L)), 1),
    ]
    if after is Some((finds, does)) {
      taken.push(in_turn(then_step(finds, does), 2))
    }
    w.on(book.born(), [in_turn(count(1_000_000L), 0)])
    w.on(f.st.enters(H), taken)
    w.on(f.st.enters(D), [
      in_turn(count(100L), 0),
      in_turn(
        @m.at(
          book,
          e => @m.by_maybe(e[f.next], none=@m.skip(why="it leads nowhere")),
          more(f.n, 100L),
        ),
        1,
      ),
    ])
    w.when_asked(tidy, (i, me) => {
      let { here, one, two, by, edit, } = i
      let i = Asked_::{ here, one, two, by, edit, me, }
      ones.mapi((nth, one) => one.step(i, nth, set))
    })
  })
}

///|
/// A book by hand. `nr`: on which shelf, 1 or 2; `next`: the place of the book it leads to.
priv struct Row_book {
  nr : Int32
  k : Int64
  next : Int32?
  mut n : Int64
  mut m : Int64
  mut st : String
  /// At the beginning of the layer; empty where it is made in it.
  mut was : String
  mut here : String
}

///|
priv struct Shelves {
  books : Array[Row_book]
  after : (Finds_then, Does_then)?
  /// What each shelf has.
  most : Array[Int64]
  by : Int64
  edit : Int64?
  few : Bool
}

///|
fn Shelves::counted(self : Shelves, nr : Int32) -> Array[Row_book] {
  self.books.filter(b => {
    b.nr == nr && (b.st == "h" || (!self.few && b.st == "p"))
  })
}

///|
fn Shelves::sum(self : Shelves, nr : Int32) -> Int64 {
  self.counted(nr).fold(init=0L, (s, b) => s + b.n)
}

///|
fn Shelves::held(self : Shelves, nr : Int32) -> Int64 {
  self.books.filter(b => b.nr == nr && b.st == "h").length().to_int64()
}

///|
fn Shelves::last(self : Shelves, nr : Int32) -> Int64 {
  let all = self.counted(nr)
  all.sort_by((a, b) => b.k.compare(a.k))
  if all is [b, ..] {
    b.n
  } else {
    0L
  }
}

///|
fn Shelves::first(self : Shelves, nr : Int32) -> Int64 {
  let all = self.counted(nr)
  all.sort_by((a, b) => a.k.compare(b.k))
  if all is [b, ..] {
    b.n
  } else {
    0L
  }
}

///|
/// The two books that are named are the first two.
fn Shelves::q(self : Shelves, q : Q) -> Bool {
  match q {
    MostIs(n) => self.most[0] >= n
    OneHas(n) => self.books[0].n < n
    ByIs(n) => self.by >= n
    MineIs(n) => self.most[1] >= n
  }
}

///|
fn Shelves::which(self : Shelves, which : WhichBook) -> Int32 {
  match which {
    One => 0
    Two => 1
    Either(q) => if self.q(q) { 0 } else { 1 }
  }
}

///|
fn Shelves::at(self : Shelves, on : AtShelf) -> Int32 {
  match on {
    Here => 1
    Of(which) => self.books[self.which(which)].nr
  }
}

///|
fn Shelves::num(self : Shelves, num : Num) -> Int64 {
  match num {
    Nr(k) => k
    AsMost => self.most[0]
    AsOne => self.books[0].n
  }
}

///|
fn Shelves::told(self : Shelves, v : Val) -> Int64 {
  match v {
    Is_(n) => n
    NOfOne => self.books[0].n
    MostOfHere => self.most[0]
    If_(q) => if self.q(q) { 1L } else { 3L }
    _ => self.by
  }
}

///|
fn Shelves::val(self : Shelves, v : Val, b : Row_book, on_n : Bool) -> Int64 {
  match v {
    KOf => b.k
    OtherOne => if on_n { b.m } else { b.n }
    MostOf | LimOf => self.most[b.nr - 1]
    SumOf => self.sum(b.nr)
    LastOf => self.last(b.nr)
    FirstOf => self.first(b.nr)
    Add_(n) => (if on_n { b.n } else { b.m }) + n
    If_(q) => if self.q(q) { 1L } else { b.k }
    _ => self.told(v)
  }
}

///|
fn Shelves::is_(self : Shelves, asks : Asks_, b : Row_book) -> Bool {
  let most = self.most[b.nr - 1]
  match asks {
    Any_ => true
    NIs(n) => b.n < n
    MIs(n) => b.m < n
    Free => b.st == "p"
    KUnder => b.k < self.most[0]
    KUnderLim => b.k < most
    Told(q) => self.q(q)
    SumIs(n) => self.sum(b.nr) < n
    HeldIs(n) => self.held(b.nr) < n
    LastIs(n) => self.last(b.nr) < n
    Open_(on, n) => {
      let nr = self.at(on)
      self.most[nr - 1] >= 1L && self.held(nr) < n
    }
    Small => b.n < 2L
    Roomy => most >= 2L
    JustMade => b.was == ""
    Judged_(total) => (if total { self.sum(b.nr) } else { b.n }) < self.by
  }
}

///|
fn Deed_::way(self : Deed_) -> String {
  "\{self.move_} \{self.n is Some(_)} \{self.m is Some(_) || self.edit}"
}

///|
fn Shelves::deed(
  self : Shelves,
  one : OnShelf,
  b : Row_book,
  nth : Int32,
) -> Unit raise No_ {
  let { n, m, edit, move_, } = one.deed
  let n = if n is Some(v) { self.val(v, b, true) } else { b.n }
  let m = if edit {
    self.edit.unwrap_or(b.m)
  } else if m is Some(v) {
    self.val(v, b, false)
  } else {
    b.m
  }
  // What a new one is given that does not come of its host is what there was before.
  let made = one.new_.map(new => {
    (new.on.map(on => self.at(on)), new.n.map(v => self.told(v)), new.next)
  })
  if move_ != 0 {
    let to = if move_ == 1 { "h" } else { "d" }
    // Reached already only where the same transition has brought it there.
    if b.st == to && b.here == one.way() {
      return
    }
    guard b.st == "p" || (b.st == "h" && to == "d") else { raise No_ }
    b.st = to
    b.here = one.way()
  }
  b.n = n
  b.m = m
  if made is Some((on, n, next)) {
    let nr = on.unwrap_or(b.nr)
    let k = 20L + nth.to_int64()
    guard !self.books.any(o => o.nr == nr && o.k == k) else { raise No_ }
    self.make(nr, k, n.unwrap_or(b.n), next)
  }
}

///|
/// WhichBook transition a rule makes of a book, with all it does along with it.
fn OnShelf::way(self : OnShelf) -> String {
  "\{self.deed.way()} \{self.new_ is Some(_)}"
}

///|
fn Shelves::make(
  self : Shelves,
  nr : Int32,
  k : Int64,
  n : Int64,
  next : Bool,
) -> Unit {
  self.books.push({
    nr,
    k,
    next: if next {
      Some(0)
    } else {
      None
    },
    n,
    m: 0L,
    st: "p",
    was: "",
    here: "",
  })
}

///|
/// `turned`: a set in any order is gone through from the other end.
fn Shelves::does(
  self : Shelves,
  one : OnShelf,
  nth : Int32,
  set : Bool,
  turned : Bool,
) -> Unit raise No_ {
  let body = (b : Row_book) => {
    if self.is_(one.asks, b) {
      self.deed(one, b, nth)
    }
  }
  let with_ = (nr : Int32, k : Int64) => {
    self.books.iter().find_first(b => b.nr == nr && b.k == k)
  }
  match one.finds {
    The(which) => body(self.books[self.which(which)])
    Next(which, must) =>
      match self.books[self.which(which)].next {
        Some(at) => body(self.books[at])
        None => if must { raise No_ }
      }
    With(on, num, must) =>
      match with_(self.at(on), self.num(num)) {
        Some(b) => body(b)
        None => if must { raise No_ }
      }
    Sure(on, num, n) => {
      let (nr, k) = (self.at(on), self.num(num))
      if with_(nr, k) is None {
        self.make(nr, k, self.told(n), false)
      }
      body(with_(nr, k).unwrap())
    }
    All_(on, order, take, old) => {
      let nr = self.at(on)
      let all = self.books.filter(b => b.nr == nr && !(old && b.was == ""))
      let up = (yes : Bool, by : Int32) => if yes { by } else { -by }
      all.sort_by((a, b) => {
        match order {
          ByNumber(yes) => up(yes, a.k.compare(b.k))
          ByN(yes) => {
            let by = up(yes, a.n.compare(b.n))
            if by == 0 {
              a.k.compare(b.k)
            } else {
              by
            }
          }
          AnyOrder => up(!turned, a.k.compare(b.k))
        }
      })
      let mut left = take.unwrap_or(1000)
      for b in all {
        if left == 0 {
          break
        }
        if set && one.asks.by_set() && !self.is_(one.asks, b) {
          continue
        }
        left -= 1
        body(b)
      }
    }
    Shelf_(on, v) => {
      let nr = self.at(on)
      self.most[nr - 1] = match v {
        SumOf => self.sum(nr)
        LastOf => self.last(nr)
        FirstOf => self.first(nr)
        Add_(n) => self.most[nr - 1] + n
        _ => self.told(v)
      }
    }
  }
}

///|
/// What a book does that has been taken, to the others and to itself. It is known to the rule as it is
/// when its turn comes. `had`: what it had when the layer began.
fn Shelves::then_does(
  self : Shelves,
  finds : Finds_then,
  does : Does_then,
  it : Int32,
  had : Int64,
) -> Unit raise No_ {
  let cause = self.books[it]
  let body = (b : Row_book) => {
    match does {
      Drop => if b.st == "p" || b.st == "h" { b.st = "d" }
      AddIts => b.n += cause.n
      TellWas => b.m = had
      TellSum => b.m = self.sum(b.nr)
      Another => {
        let k = b.k + 100L
        guard !self.books.any(o => o.nr == b.nr && o.k == k) else { raise No_ }
        self.books.push({
          nr: b.nr,
          k,
          next: Some(it),
          n: cause.n,
          m: 0L,
          st: "p",
          was: "",
          here: "",
        })
      }
    }
  }
  match finds {
    NextNumber =>
      if self.books
        .iter()
        .find_first(b => b.nr == cause.nr && b.k == cause.k + 1L)
        is Some(b) {
        body(b)
      }
    Led => if cause.next is Some(at) { body(self.books[at]) }
    Itself => body(cause)
    Lesser(order) => {
      let all = self.books.filter(b => b.nr == cause.nr)
      all.sort_by((a, b) => {
        let by = match order {
          ByN(up) => if up { a.n.compare(b.n) } else { b.n.compare(a.n) }
          ByNumber(false) => b.k.compare(a.k)
          _ => 0
        }
        if by == 0 {
          a.k.compare(b.k)
        } else {
          by
        }
      })
      // Each is asked when its turn comes.
      for b in all {
        if b.n < cause.n {
          body(b)
        }
      }
    }
  }
}

///|
/// What comes of it, layer by layer: of a row only what it has come to, and was not before.
fn Shelves::ends(self : Shelves) -> String raise No_ {
  while true {
    let line = Array::makei(self.books.length(), i => i)
    line.sort_by((i, j) => {
      let (a, b) = (self.books[i], self.books[j])
      let by = a.nr.compare(b.nr)
      if by == 0 {
        a.k.compare(b.k)
      } else {
        by
      }
    })
    let had = self.books.map(b => b.n)
    let made = line.filter(i => self.books[i].was == "")
    let (taken, dropped) = ([], [])
    for i in line {
      let b = self.books[i]
      if b.st != b.was {
        match b.st {
          "h" => taken.push(i)
          "d" => dropped.push(i)
          _ => ()
        }
      }
      b.was = b.st
      b.here = ""
    }
    guard made is [_, ..] || taken is [_, ..] || dropped is [_, ..] else {
      break
    }
    for one in [(made, 1_000_000L), (taken, 10_000L), (dropped, 100L)] {
      for i in one.0 {
        self.most[self.books[i].nr - 1] += one.1
      }
    }
    for i in taken {
      self.books[i].m += 10L
    }
    for i in dropped {
      if self.books[i].next is Some(at) {
        self.books[at].n += 100L
      }
    }
    if self.after is Some((finds, does)) {
      for i in taken {
        self.then_does(finds, does, i, had[i])
      }
    }
  }
  let books = self.books.copy()
  books.sort_by((a, b) => {
    let by = a.nr.compare(b.nr)
    if by == 0 {
      a.k.compare(b.k)
    } else {
      by
    }
  })
  "\{books.map(b => "\{b.nr} \{b.k} \{b.n} \{b.m} \{b.st}").join(", ")} | \{self.most.map(n => "\{n}").join(", ")}"
}

///|
/// One case, on both databases, and by hand as well.
async fn Case::is_(self : Case, name : String, expect : String) -> Unit {
  for set in [false, true] {
    let hand = self.by_hand(set)
    guard (expect == "needs an order" && hand.length() > 1) || hand == [expect] else {
      fail("\{name}: by hand it comes to \{@debug.to_string(hand)}")
    }
    on_both(name, expect, async fn(store) { self.by_engine(store, set).0 })
  }
}

///|
/// Whether two rules are about one row hangs on a number that they may change: once that is not known,
/// it stays unknown, or what they may do would never be told. The checks at random have found these.
async test "whether two are about the same row hangs on what they do" {
  let num = (v : Val) => {
    ({ n: Some(v), m: None, edit: false, move_: 0, } : Deed_)
  }
  let rule = (finds : Finds, asks : Asks_, deed : Deed_, place : Int32?) => {
    ({ finds, asks, deed, new_: None, place, } : OnShelf)
  }
  let case = (
    ones : Array[OnShelf],
    books : Array[(Int32, Int64, Int64, Int64, String, Int32?)],
    by : Int64,
    few : Bool,
  ) => {
    ({ ones, books, most: [2L, 2L], by, edit: None, few, after: None, } : Case)
  }
  case(
    [
      rule(
        Sure(Here, AsOne, KOf),
        MIs(2L),
        {
          n: Some(MostOfHere),
          m: Some(If_(MostIs(3L))),
          edit: false,
          move_: 1,
        },
        None,
      ),
      rule(Sure(Here, Nr(1L), LimOf), HeldIs(1L), num(Is_(2L)), None),
    ],
    [
      (1, 1L, 1L, 0L, "p", None),
      (2, 2L, 2L, 0L, "p", None),
      (2, 3L, 0L, 1L, "h", None),
    ],
    1L,
    false,
  ).is_(
    "the number of the first says which the first is about", "needs an order",
  )
  case(
    [
      rule(
        Sure(Of(Either(OneHas(4L))), Nr(2L), OtherOne),
        Free,
        num(If_(OneHas(2L))),
        Some(0),
      ),
      rule(
        All_(Here, ByNumber(true), Some(1), false),
        HeldIs(2L),
        { n: Some(LimOf), m: None, edit: false, move_: 1, },
        Some(1),
      ),
      {
        ..rule(Sure(Here, AsMost, Add_(2L)), NIs(1L), num(MostOfHere), Some(2)),
        new_: Some({ on: Some(Here), n: None, next: true, }),
      },
    ],
    [
      (1, 1L, 3L, 0L, "p", None),
      (2, 2L, 1L, 2L, "h", None),
      (2, 3L, 4L, 2L, "p", None),
    ],
    2L,
    true,
  ).is_(
    "the first and the last may be about one row, and it is said which comes first",
    "1 1 2 10 h, 1 2 2 0 p, 2 2 1 2 h, 2 3 4 2 p | 1010002, 2",
  )
}

///|
/// Several are taken at once, and each makes another beside every one with less than it has: also
/// beside those that one before it has made.
async test "each of several makes rows of those that the one before it has made" {
  let taken = (order : Row_order) => {
    let one : OnShelf = {
      finds: All_(Here, order, None, true),
      asks: Free,
      deed: { n: None, m: None, edit: false, move_: 1, },
      new_: None,
      place: Some(0),
    }
    one
  }
  let case = (books : Array[(Int32, Int64, Int64, Int64, String, Int32?)]) => {
    (
      {
        ones: [taken(ByNumber(true))],
        after: Some((Lesser(ByNumber(true)), Another)),
        books,
        most: [0L, 0L],
        by: 1L,
        edit: None,
        few: false,
      } : Case)
  }
  case([
    (1, 1L, 5L, 0L, "p", None),
    (1, 2L, 9L, 0L, "p", None),
    (2, 3L, 1L, 0L, "p", None),
  ]).is_(
    "one of the two makes one", "1 1 5 10 h, 1 2 9 10 h, 1 101 9 0 p, 2 3 1 0 p | 1020000, 0",
  )
  case([
    (1, 1L, 1L, 0L, "p", None),
    (1, 2L, 2L, 0L, "p", None),
    (1, 3L, 3L, 0L, "p", None),
    (1, 4L, 4L, 0L, "p", None),
    (1, 5L, 5L, 0L, "p", None),
    (1, 6L, 6L, 0L, "p", None),
  ]).is_("two would make one with the same number", "refused")
}

///|
/// Two set one number to the same words. That is the same number only where nobody changes what they
/// are told by: here one of them has its turn after the row that is named has got another number.
async test "two that set the same words set the same only where the words stay the same" {
  let to_shelf = (v : Val, place : Int32?) => {
    let one : OnShelf = {
      finds: Shelf_(Here, v),
      asks: Any_,
      deed: { n: None, m: None, edit: false, move_: 0, },
      new_: None,
      place,
    }
    one
  }
  let case = (v : Val) => {
    let one : OnShelf = {
      finds: The(One),
      asks: Any_,
      deed: { n: Some(ByIt), m: None, edit: false, move_: 0, },
      new_: None,
      place: Some(0),
    }
    (
      {
        ones: [to_shelf(v, None), one, to_shelf(v, Some(1))],
        after: None,
        books: [(1, 1L, 0L, 0L, "p", None), (2, 2L, 0L, 0L, "p", None)],
        most: [3L, 3L],
        by: 1L,
        edit: None,
        few: false,
      } : Case)
  }
  on_both("the number of the row that is named", "needs an order", async fn(
    store,
  ) {
    case(NOfOne).by_engine(store, true).0
  })
  case(ByIt).is_("the number that is told", "1 1 1 0 p, 2 2 0 0 p | 1, 3")
}

///|
/// A row is new to every rule of the dispatch in which it has been made, and not to that alone which
/// has made it.
async test "a row that another rule has made is new to the one that finds it" {
  let makes : OnShelf = {
    finds: The(One),
    asks: Any_,
    deed: { n: Some(Is_(4L)), m: None, edit: false, move_: 0, },
    new_: Some({ on: None, n: Some(Is_(2L)), next: false, }),
    place: Some(0),
  }
  let finds : OnShelf = {
    finds: All_(Here, ByNumber(true), None, false),
    asks: JustMade,
    deed: { n: Some(Is_(9L)), m: None, edit: false, move_: 0, },
    new_: None,
    place: Some(1),
  }
  let case : Case = {
    ones: [makes, finds],
    after: None,
    books: [(1, 1L, 0L, 0L, "p", None), (1, 2L, 0L, 0L, "p", None)],
    most: [3L, 3L],
    by: 1L,
    edit: None,
    few: false,
  }
  case.is_(
    "only the new one gets the number", "1 1 4 0 p, 1 2 0 0 p, 1 20 9 0 p | 1000003, 3",
  )
}
