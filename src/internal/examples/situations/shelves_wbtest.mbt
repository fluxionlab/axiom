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
let shelf_pen : @m.Pen[Shelf] = @m.pen(@m.name("Shelf"), c => {
  nr: c.col("nr", @m.int),
  most: c.mutable("most", @m.int),
  sum: c.derived("sum", @m.int),
  held: c.derived("held", @m.int),
  last: c.derived("last", @m.opt(@m.int)),
  first: c.derived("first", @m.opt(@m.int)),
})

///|
let shelf : @m.Entity[Shelf] = shelf_pen.entity()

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
let book_pen : @m.Pen[Book] = @m.pen(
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
let book : @m.Entity[Book] = book_pen.entity()

///|
struct Tidy {
  here : @m.Field[Tidy, @m.Id[Shelf], @m.Found]
  one : @m.Field[Tidy, @m.Id[Book], @m.Found]
  two : @m.Field[Tidy, @m.Id[Book], @m.Found]
  by : @m.Field[Tidy, Int64, @m.Told]
  edit : @m.Field[Tidy, @m.Edit[Int64], @m.Told]
}

///|
struct Tidier {
  shelf : @m.Field[Tidier, @m.Id[Shelf], @m.Link]
}

///|
let tidier_pen : @m.Pen[Tidier] = @m.pen(@m.name("Tidier"), c => {
  shelf: c.refers("shelf_id", shelf.name),
})

///|
let tidier : @m.Entity[Tidier] = tidier_pen.entity()

///|
/// Whoever sorts them has a shelf himself: the second one.
let who_tidies : @m.Who[Tidier] = @m.callers(
  "tidier",
  of=tidier,
  never_stops="for this example",
)

///|
let tidy : @m.Interaction[Tidy, Unit, Tidier] = @m.interaction(
  "SortBooks",
  who=who_tidies,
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
  me : @m.Me[Tidy, Tidier]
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
/// `move_`: 1 it is taken, 2 dropped, 3 removed, and then nothing else is done.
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
/// has afterwards, or with this; and which one it leads to.
#derive(Debug)
priv struct New_book {
  on : AtShelf?
  n : Val?
  leads : Leads
}

///|
#derive(Debug)
priv enum Leads {
  Nowhere
  ToFirst
  /// To the row its rule is about, which may have been made by the same rule.
  ToHost
}

///|
#derive(Debug)
priv enum Finds {
  /// This one, which another may have removed, and whether it has to be there.
  The(WhichBook, Bool)
  /// The one it leads to, and whether there has to be one.
  Next(WhichBook, Bool)
  With(AtShelf, Num, Bool)
  /// The one with this number, or a new one that is given this.
  Sure(AtShelf, Num, Val)
  /// Those on a shelf: in which order, how many at most, whether only the old ones, and whether there
  /// has to be one.
  All_(AtShelf, Row_order, Int32?, Bool, Bool)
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
  /// The one with the number that it has got, which others change.
  ItsNumber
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
/// When they do that, one after the other: in the order they stand in; or by what their shelf has, or by
/// their own number, as it is when the layer begins, and only then in that order; or nothing is said.
#derive(Eq, Debug)
priv enum Turn_ {
  ByShelf
  ByWhatItHas(Bool)
  ByItsNumber(Bool)
  Unsaid
}

///|
let shelf_shut : @m.Refusal = @m.refusal("shelf_shut")

///|
fn librarian(held : Int64) -> @m.Who[Shelf] {
  @m.callers("librarian", of=shelf, live=me => {
    [(me[shelf.f.most].at_least(@m.lit(1L)), shelf_shut)]
  }).only(
    "with_fewer_than_\{held}",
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
    MineIs(n) => i.me[tidier.f.shelf.then(shelf.f.most)].at_least(@m.lit(n))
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
/// The same of a shelf.
fn Val::of_shelf(
  self : Val,
  i : Asked_,
  x : @m.Host[Shelf, Tidy],
  e : @m.Event[Shelf, Tidy],
) -> @m.Expr[Shelf, Tidy, Int64] {
  let f = shelf.f
  match self {
    MostOf => x[f.most]
    SumOf => x[f.sum]
    LastOf => x[f.last].or(@m.lit(0L))
    FirstOf => x[f.first].or(@m.lit(0L))
    Add_(n) => x[f.most] + @m.lit(n)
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
/// The number of the book that this rule makes.
fn by_itself(nth : Int32) -> Int64 {
  20L + nth.to_int64()
}

///|
/// A rule about a set makes one for each of its rows: the number of that row, and so much more. Two rules
/// never come to the same number by that.
fn of_a_set(nth : Int32) -> Int64 {
  [1_000L, 10_000L, 100_000L][nth]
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
  if self.deed.move_ == 3 {
    return book_pen.apply(x.remove())
  }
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
      book_pen.born(after => {
        [
          f.shelf.from(
            match new.on {
              Some(on) => on.ex(i, e)
              None => after[f.shelf]
            },
          ),
          f.next.from(
            match new.leads {
              Nowhere => @m.none()
              ToFirst => @m.some(e[i.one])
              ToHost => @m.some(x.id())
            },
          ),
          f.k.from(
            if self.finds is All_(_, _, _, _, _) {
              x[f.k] + @m.lit(of_a_set(nth))
            } else {
              @m.lit(by_itself(nth))
            },
          ),
          f.n.from(
            match new.n {
              Some(v) => v.ex(i, x, e, f.n, f.m)
              None => after[f.n]
            },
          ),
          f.m.from(@m.lit(0L)),
          f.st.born(P),
        ]
      }),
    )
  }
  book_pen.apply(all[0], more=all[1:].to_owned())
}

///|
/// Whether it writes or reads what a shelf has, and whether it writes or reads anything of a book, or what is counted of
/// the books.
fn OnShelf::is_about(self : OnShelf) -> (Bool, Bool) {
  let vals = []
  let asked = []
  let from = []
  let mut by_most = false
  match self.finds {
    The(which, _) | Next(which, _) => from.push(AtShelf::Of(which))
    With(on, num, _) => {
      from.push(on)
      by_most = num is AsMost
    }
    Sure(on, num, n) => {
      from.push(on)
      vals.push(n)
      by_most = num is AsMost
    }
    All_(on, _, _, _, _) => from.push(on)
    Shelf_(on, v) => {
      from.push(on)
      vals.push(v)
    }
  }
  if self.new_ is Some(new) {
    if new.on is Some(on) {
      from.push(on)
    }
    if new.n is Some(v) {
      vals.push(v)
    }
  }
  for v in [self.deed.n, self.deed.m] {
    if v is Some(v) {
      vals.push(v)
    }
  }
  match self.asks {
    Told(q) => asked.push(q)
    Open_(on, _) => from.push(on)
    _ => ()
  }
  for v in vals {
    if v is If_(q) {
      asked.push(q)
    }
  }
  for on in from {
    if on is Of(Either(q)) {
      asked.push(q)
    }
  }
  let of_shelf = self.finds is Shelf_(_, _)
  (
    of_shelf ||
    by_most ||
    self.asks is (KUnder | KUnderLim | Open_(_, _) | Roomy) ||
    vals.any(v => v is (MostOf | LimOf | MostOfHere)) ||
    asked.any(q => q is (MostIs(_) | MineIs(_))),
    !of_shelf ||
    self.new_ is Some(_) ||
    vals.any(v => v is (SumOf | LastOf | FirstOf | NOfOne)) ||
    asked.any(q => q is OneHas(_)) ||
    from.any(on => on is Of(_)),
  )
}

///|
/// Where it stands among these: in what a shelf has if it meets another there, which is so only where one of the two
/// writes that, and in the books if it meets another in those.
fn[H] OnShelf::in_line(
  self : OnShelf,
  nth : Int32,
  among : Array[OnShelf],
  cases : @m.Cases[H, Tidy],
) -> @m.Cases[H, Tidy] {
  guard self.place is Some(place) else { cases }
  let of_shelf = self.finds is Shelf_(_, _)
  let (by_most, by_books) = self.is_about()
  let mut in_most = false
  let mut in_books = false
  for at, one in among {
    guard at != nth else { continue }
    let about = one.is_about()
    in_most = in_most ||
      (by_most && about.0 && (of_shelf || one.finds is Shelf_(_, _)))
    in_books = in_books || (by_books && about.1)
  }
  let cases = if in_books || (!in_most && !of_shelf) {
    book_pen.in_turn(place~, cases)
  } else {
    cases
  }
  if in_most || (!in_books && of_shelf) {
    shelf_pen.in_turn(place~, cases)
  } else {
    cases
  }
}

///|
/// `set`: what a set can ask itself it does, and it is not left to the arm. `among`: all the rules, this one too.
fn OnShelf::step(
  self : OnShelf,
  i : Asked_,
  nth : Int32,
  set : Bool,
  among : Array[OnShelf],
) -> @m.Step[Tidy] {
  let f = book.f
  let set = self.finds is All_(_, _, _, _, _) && set && self.asks.by_set()
  let cases = (x : BH, e : @m.Event[Book, Tidy]) => {
    let skip = @m.skip(why="it does not hold")
    let cases = if set || self.asks is Any_ {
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
    self.in_line(nth, among, cases)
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
  match self.finds {
    The(which, must) =>
      @m.at(book, e => @m.by_id(which.ex(i, e), missing=none(must)), cases)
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
          @m.by_maybe(next, none=none(must), missing=none(must))
        },
        cases,
      )
    With(on, num, must) =>
      @m.at(book, e => @m.by_key(key(on, num, e), missing=none(must)), cases)
    Sure(on, num, n) =>
      @m.at(
        book,
        e => {
          book_pen.or_born(key(on, num, e), [
            f.next.from(@m.none()),
            f.n.from(n.told(i, e)),
            f.m.from(@m.lit(0L)),
            f.st.born(P),
          ])
        },
        cases,
      )
    All_(on, order, take, old, must) =>
      @m.each(
        book,
        within=f.shelf,
        of=e => on.ex(i, e),
        where_=(x, e) => if set { self.asks.raw(i, x, e) } else { @m.lit(true) },
        through=match order {
          ByNumber(up) =>
            in_turn_or_first(
              take,
              if up {
                f.k.rising()
              } else {
                f.k.falling()
              },
            )
          ByN(up) =>
            in_turn_or_first(
              take,
              if up {
                f.n.rising()
              } else {
                f.n.falling()
              },
              more=[f.k.rising()],
            )
          AnyOrder =>
            match take {
              Some(n) => @m.any_few(n, why="each on its own")
              None => @m.any_order(why="each on its own")
            }
        },
        rows=if old { @m.OnlyOld } else { @m.WithNew },
        if_none=if must { Some(no) } else { None },
        cases,
      )
    Shelf_(on, v) =>
      @m.at(shelf, e => @m.by_id(on.ex(i, e)), (x, e) => {
        let more = []
        if self.new_ is Some(new) {
          more.push(
            book_pen.born(after => {
              [
                f.shelf.from(
                  match new.on {
                    Some(on) => on.ex(i, e)
                    None => x.id()
                  },
                ),
                f.next.from(
                  if new.leads is ToFirst {
                    @m.some(e[i.one])
                  } else {
                    @m.none()
                  },
                ),
                f.k.from(@m.lit(by_itself(nth))),
                f.n.from(
                  match new.n {
                    Some(v) => v.of_shelf(i, x, e)
                    None => after[shelf.f.most]
                  },
                ),
                f.m.from(@m.lit(0L)),
                f.st.born(P),
              ]
            }),
          )
        }
        self.in_line(
          nth,
          among,
          @m.always(
            shelf_pen.apply(x.set(shelf.f.most, v.of_shelf(i, x, e)), more~),
          ),
        )
      })
  }
}

///|
/// Through the books in this order, or only so many of the first of them.
fn in_turn_or_first(
  take : Int32?,
  by : @m.RowOrder[Book],
  more~ : Array[@m.RowOrder[Book]] = [],
) -> @m.Through[Book] {
  match take {
    Some(n) => @m.only_first(n, by~, more~)
    None => book_pen.rows_in_turn(by=[by, ..more])
  }
}

///|
/// `turn`: where it stands among the others.
fn then_step(
  finds : Finds_then,
  does : Does_then,
  turn : (@m.Event[Book, Book], @m.Cases[Book, Book]) -> @m.Cases[Book, Book],
) -> @m.Step[Book] {
  let f = book.f
  let cases = (x : @m.Host[Book, Book], e : @m.Event[Book, Book]) => {
    let cases = match does {
      Drop =>
        @m.when(
          x[f.st].among([P, H]),
          book_pen.apply(x.moves(f.st, from=[P, H], to=D, or_refuse=no)),
        ).otherwise(@m.skip(why="it is dropped"))
      AddIts => @m.always(book_pen.apply(x.set(f.n, x[f.n] + e[f.n])))
      TellWas => @m.always(book_pen.apply(x.set(f.m, e.was(f.n))))
      TellSum =>
        @m.always(book_pen.apply(x.set(f.m, x[f.shelf.then(shelf.f.sum)])))
      Another =>
        @m.always(
          book_pen.births(_ => {
            [
              f.shelf.from(x[f.shelf]),
              f.next.from(@m.some(e.id())),
              f.k.from(x[f.k] + @m.lit(100L)),
              f.n.from(e[f.n]),
              f.m.from(@m.lit(0L)),
              f.st.born(P),
            ]
          }),
        )
    }
    turn(e, cases)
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
    ItsNumber =>
      @m.at(
        book,
        e => {
          @m.by_key(
            [f.shelf.matches(e[f.shelf]), f.k.matches(e[f.n])],
            missing=@m.skip(why="nobody has it"),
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
        through=match order {
          ByN(up) =>
            book_pen.rows_in_turn(by=[
              if up {
                f.n.rising()
              } else {
                f.n.falling()
              },
              f.k.rising(),
            ])
          ByNumber(false) => book_pen.rows_in_turn(by=[f.k.falling()])
          _ => book_pen.rows_in_turn(by=[f.k.rising()])
        },
        cases,
      )
    Itself => @m.at(book, _ => @m.own_row(), cases)
  }
}

///|
/// In the order in which the books stand that have caused it: by their shelves, and then by their numbers.
fn[H] as_they_stand(e : @m.Event[H, Book]) -> Array[@m.InTurn[H, Book]] {
  let f = book.f
  [e[f.shelf.then(shelf.f.nr)].first_least(), e[f.k].first_least()]
}

///|
/// The rules, and what comes of a book having been made, taken or dropped: the shelf counts it, a book
/// that is taken gets ten more, and the one that a dropped one leads to a hundred; and then `after`,
/// for each that is taken, in the order of `turn`.
fn shelves_module(
  ones : Array[OnShelf],
  after : (Finds_then, Does_then)?,
  turn~ : Turn_,
  set~ : Bool,
  few~ : Bool,
  turned~ : Bool = false,
) -> @m.Module {
  let f = book.f
  @m.module_(
    "shelves",
    [shelf.part(), tidier.part(), book.part(), tidy.part()],
    wires=w => {
      let counted = (x : @m.Raw[Book, @m.Plain]) => {
        x[f.st].among(if few { [H] } else { [P, H] })
      }
      w.compute(
        shelf.f.sum,
        @m.sum(book, by=f.shelf, value=x => x[f.n], where_=counted),
      )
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
      let count = (n : Int64, place : Int32) => {
        @m.at(shelf, e => @m.by_id(e[f.shelf]), (x, e) => {
          shelf_pen.in_turn(
            place~,
            by=as_they_stand(e),
            @m.always(
              shelf_pen.apply(x.set(shelf.f.most, x[shelf.f.most] + @m.lit(n))),
            ),
          )
        })
      }
      let more = (at : @m.Field[Book, Int64, @m.Mutable], n : Int64) => {
        (x : @m.Host[Book, Book], e : @m.Event[Book, Book]) => {
          book_pen.in_turn(
            place=1,
            by=as_they_stand(e),
            @m.always(book_pen.apply(x.set(at, x[at] + @m.lit(n)))),
          )
        }
      }
      let taken = [
        count(10_000L, 0),
        @m.at(book, _ => @m.own_row(), more(f.m, 10L)),
      ]
      if after is Some((finds, does)) {
        let first = (up : Bool, x : @m.Expr[Book, Book, Int64]) => {
          if up {
            x.first_least()
          } else {
            x.first_greatest()
          }
        }
        taken.push(
          then_step(finds, does, (e, cases) => {
            let by = match turn {
              ByShelf => as_they_stand(e)
              ByWhatItHas(up) =>
                [first(up, e[f.shelf.then(shelf.f.most)]), ..as_they_stand(e)]
              ByItsNumber(up) => [first(up, e[f.n]), ..as_they_stand(e)]
              Unsaid => return cases
            }
            book_pen.in_turn(place=2, by~, cases)
          }),
        )
      }
      w.on(book.born(), [count(1_000_000L, 1)])
      if turned {
        taken.rev_in_place()
      }
      w.on(f.st.enters(H), taken)
      w.on(f.st.enters(D), [
        count(100L, 2),
        @m.at(
          book,
          e => {
            @m.by_maybe(
              e[f.next],
              none=@m.skip(why="it leads nowhere"),
              missing=@m.skip(why="it is gone"),
            )
          },
          more(f.n, 100L),
        ),
      ])
      w.when_asked(tidy, (i, me) => {
        let { here, one, two, by, edit, } = i
        let i = Asked_::{ here, one, two, by, edit, me, }
        let steps = ones.mapi((nth, one) => one.step(i, nth, set, ones))
        if turned {
          steps.rev_in_place()
        }
        steps
      })
    },
  )
}

///|
/// Why nothing comes of it.
priv suberror Stops {
  Stops(String)
}

///|
/// A book by hand. `nr`: on which shelf, 1 or 2; `next`: the place of the book it leads to.
priv struct Row_book {
  nr : Int32
  k : Int64
  next : Int32?
  mut n : Int64
  /// What it was laid down or born with.
  first_n : Int64
  mut m : Int64
  mut st : String
  /// At the beginning of the layer; empty where it is made in it.
  mut was : String
  mut here : String
  mut gone : Bool
}

///|
priv struct Shelves {
  books : Array[Row_book]
  after : (Finds_then, Does_then)?
  turn : Turn_
  /// What each shelf has.
  most : Array[Int64]
  by : Int64
  edit : Int64?
  few : Bool
  /// Which rows are come upon, and what is found out about them.
  met : Array[String]
  /// Whether it is told as well what a rule would do to a row for which its condition does not hold.
  would : Bool
  /// Whether the rows of a set of which no order is said find nothing of each other, as it is where each goes
  /// by what was there. Else they are gone through one after the other, for it may not matter.
  apart : Bool
}

///|
/// Those that are there.
fn Shelves::there(self : Shelves) -> Array[Row_book] {
  self.books.filter(b => !b.gone)
}

///|
/// The one with this place, to read it.
fn Shelves::book(self : Shelves, at : Int32) -> Row_book raise Stops {
  let b = self.books[at]
  guard !b.gone else { raise self.stops("read of a row that is gone") }
  b
}

///|
fn Shelves::counted(self : Shelves, nr : Int32) -> Array[Row_book] {
  self
  .there()
  .filter(b => b.nr == nr && (b.st == "h" || (!self.few && b.st == "p")))
}

///|
fn Shelves::sum(self : Shelves, nr : Int32) -> Int64 {
  self.counted(nr).fold(init=0L, (s, b) => s + b.n)
}

///|
fn Shelves::held(self : Shelves, nr : Int32) -> Int64 {
  self.there().filter(b => b.nr == nr && b.st == "h").length().to_int64()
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
fn Shelves::q(self : Shelves, q : Q) -> Bool raise Stops {
  let yes = match q {
    MostIs(n) => self.most[0] >= n
    OneHas(n) => self.book(0).n < n
    ByIs(n) => self.by >= n
    MineIs(n) => self.most[1] >= n
  }
  self.met.push("\{yes}")
  yes
}

///|
fn Shelves::which(self : Shelves, which : WhichBook) -> Int32 raise Stops {
  match which {
    One => 0
    Two => 1
    Either(q) => if self.q(q) { 0 } else { 1 }
  }
}

///|
fn Shelves::at(self : Shelves, on : AtShelf) -> Int32 raise Stops {
  match on {
    Here => 1
    Of(which) => self.book(self.which(which)).nr
  }
}

///|
fn Shelves::num(self : Shelves, num : Num) -> Int64 raise Stops {
  let k = match num {
    Nr(k) => k
    AsMost => self.most[0]
    AsOne => self.book(0).n
  }
  self.met.push("number \{k}")
  k
}

///|
fn Shelves::told(self : Shelves, v : Val) -> Int64 raise Stops {
  match v {
    Is_(n) => n
    NOfOne => self.book(0).n
    MostOfHere => self.most[0]
    If_(q) => if self.q(q) { 1L } else { 3L }
    _ => self.by
  }
}

///|
fn Shelves::of_shelf(self : Shelves, v : Val, nr : Int32) -> Int64 raise Stops {
  match v {
    MostOf => self.most[nr - 1]
    SumOf => self.sum(nr)
    LastOf => self.last(nr)
    FirstOf => self.first(nr)
    Add_(n) => self.most[nr - 1] + n
    _ => self.told(v)
  }
}

///|
fn Shelves::val(
  self : Shelves,
  v : Val,
  b : Row_book,
  on_n : Bool,
) -> Int64 raise Stops {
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
fn Shelves::is_(self : Shelves, asks : Asks_, b : Row_book) -> Bool raise Stops {
  let most = self.most[b.nr - 1]
  let yes = match asks {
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
  self.met.push("\{b.nr} \{b.k} \{yes}")
  yes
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
) -> Unit raise Stops {
  let { n, m, edit, move_, } = one.deed
  if move_ == 3 {
    self.removes(b)
    return
  }
  // The state is written before all else, so whether it can be left is asked before anything is worked out.
  let to = if move_ == 1 { "h" } else { "d" }
  if move_ != 0 {
    // Reached already only where the same transition has brought it there.
    if b.st == to && b.here == one.way() {
      return
    }
    guard b.st == "p" || (b.st == "h" && to == "d") else {
      raise Stops("refused")
    }
  }
  let n = if n is Some(v) { self.val(v, b, true) } else { b.n }
  let m = if edit {
    self.edit.unwrap_or(b.m)
  } else if m is Some(v) {
    self.val(v, b, false)
  } else {
    b.m
  }
  // What a new one is given is what there was before, but for what is said to be as it is afterwards.
  let made = one.new_.map(new => {
    let leads = match new.leads {
      Nowhere => None
      ToFirst => Some(0)
      ToHost => self.books.search_by(o => !o.gone && o.nr == b.nr && o.k == b.k)
    }
    (new.on.map(on => self.at(on)), new.n.map(v => self.val(v, b, true)), leads)
  })
  if move_ != 0 {
    b.st = to
    b.here = one.way()
  }
  b.n = n
  b.m = m
  // So does what is done to it at once by the rule that makes it.
  if b.was == "" {
    self.met.push("then \{n} \{m}")
  }
  if made is Some((on, n, next)) {
    let nr = on.unwrap_or(b.nr)
    let k = if one.finds is All_(_, _, _, _, _) {
      b.k + of_a_set(nth)
    } else {
      by_itself(nth)
    }
    self.make(nr, k, n.unwrap_or(b.n), next)
  }
}

///|
/// Tells what the rule would come upon in doing this, each part for itself, and changes nothing. A condition
/// that does not hold may do so when the turn of the rule comes, so what it would do then has a say in whether
/// two may meet.
fn Shelves::would_do(self : Shelves, one : OnShelf, b : Row_book) -> Unit {
  let part = (name : String, of : () -> Int64 raise Stops) => {
    let end = try of() catch {
      Stops(why) => why
    } noraise {
      n => "\{n}"
    }
    self.met.push("would \{name} \{end}")
  }
  if one.deed.n is Some(v) {
    part("n", () => self.val(v, b, true))
  }
  if one.deed.m is Some(v) {
    part("m", () => self.val(v, b, false))
  }
  if one.new_ is Some(new) {
    if new.on is Some(on) {
      part("on", () => self.at(on).to_int64())
    }
    if new.n is Some(v) {
      part("its n", () => self.val(v, b, true))
    }
  }
}

///|
fn Shelves::removes(self : Shelves, b : Row_book) -> Unit raise Stops {
  guard b.was != "" else { raise self.stops("made and removed") }
  b.gone = true
}

///|
fn Shelves::stops(self : Shelves, why : String) -> Stops {
  Stops(if self.leads_nowhere() { "refused" } else { why })
}

///|
/// Whether one that is there leads to one that is gone: that is refused when all is done, and already
/// where a rule comes upon such a one and cannot go on.
fn Shelves::leads_nowhere(self : Shelves) -> Bool {
  self.there().any(b => b.next is Some(at) && self.books[at].gone)
}

///|
/// Whether two have one number on one shelf. That is refused when all is done, and not before: a rule that comes
/// after it may stop for a reason of its own.
fn Shelves::twice(self : Shelves) -> Bool {
  let there = self.there()
  there.any(a => {
    there.any(b => !physical_equal(a, b) && a.nr == b.nr && a.k == b.k)
  })
}

///|
/// Which transition a rule makes of a book, with all it does along with it.
fn OnShelf::way(self : OnShelf) -> String {
  "\{self.deed.way()} \{self.new_ is Some(_)}"
}

///|
fn Shelves::make(
  self : Shelves,
  nr : Int32,
  k : Int64,
  n : Int64,
  next : Int32?,
) -> Unit raise Stops {
  guard !(next is Some(at) && self.books[at].gone) else {
    raise Stops("refused")
  }
  // What it is born with tells whether it may be in a set of another.
  self.met.push("born \{nr} \{k} \{n}")
  self.books.push({
    nr,
    k,
    next,
    n,
    first_n: n,
    m: 0L,
    st: "p",
    was: "",
    here: "",
    gone: false,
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
) -> Unit raise Stops {
  let body = (b : Row_book) => {
    if self.is_(one.asks, b) {
      self.deed(one, b, nth)
    } else if self.would {
      self.would_do(one, b)
    }
  }
  let with_ = (nr : Int32, k : Int64) => {
    self.there().iter().find_first(b => b.nr == nr && b.k == k)
  }
  match one.finds {
    The(which, must) => {
      let b = self.books[self.which(which)]
      if !b.gone {
        body(b)
      } else if must {
        raise Stops("refused")
      }
    }
    Next(which, must) =>
      match self.book(self.which(which)).next {
        Some(at) if !self.books[at].gone => body(self.books[at])
        _ => if must { raise Stops("refused") }
      }
    With(on, num, must) =>
      match with_(self.at(on), self.num(num)) {
        Some(b) => body(b)
        None => if must { raise Stops("refused") }
      }
    Sure(on, num, n) => {
      let (nr, k) = (self.at(on), self.num(num))
      if with_(nr, k) is None {
        self.make(nr, k, self.told(n), None)
      }
      body(with_(nr, k).unwrap())
    }
    All_(on, order, take, old, must) => {
      let nr = self.at(on)
      let all = self.there().filter(b => b.nr == nr && !(old && b.was == ""))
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
      if self.apart && order is AnyOrder {
        self.each_apart(one, nth, set, all.map(b => (b.nr, b.k)), must)
        return
      }
      let mut left = take.unwrap_or(1000)
      let mut any = false
      for b in all {
        if left == 0 {
          break
        }
        if set && one.asks.by_set() && !self.is_(one.asks, b) {
          continue
        }
        left -= 1
        any = true
        body(b)
      }
      if must && !any {
        raise Stops("refused")
      }
    }
    Shelf_(on, v) => {
      let nr = self.at(on)
      self.met.push("shelf \{nr}")
      let most = self.of_shelf(v, nr)
      let made = one.new_.map(new => {
        (
          new.on.map_or(nr, on => self.at(on)),
          new.n.map_or(most, v => self.of_shelf(v, nr)),
          if new.leads is ToFirst {
            Some(0)
          } else {
            None
          },
        )
      })
      self.most[nr - 1] = most
      if made is Some((nr, n, next)) {
        self.make(nr, by_itself(nth), n, next)
      }
    }
  }
}

///|
/// The rows of a set in no order: each finds the shelves as they were before any of them had its turn, and
/// changes its own book, or makes one.
fn Shelves::each_apart(
  self : Shelves,
  one : OnShelf,
  nth : Int32,
  set : Bool,
  all : Array[(Int32, Int64)],
  must : Bool,
) -> Unit raise Stops {
  let was = self.copy()
  let mut any = false
  for its in all {
    let w = was.copy()
    let at = w.books.search_by(b => !b.gone && (b.nr, b.k) == its).unwrap()
    if set && one.asks.by_set() && !w.is_(one.asks, w.books[at]) {
      continue
    }
    any = true
    if w.is_(one.asks, w.books[at]) {
      w.deed(one, w.books[at], nth)
    }
    self.books[at] = w.books[at]
    for new in w.books[was.books.length():] {
      self.books.push(new)
    }
  }
  if must && !any {
    raise Stops("refused")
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
) -> Unit {
  let cause = self.books[it]
  let body = (b : Row_book) => {
    match does {
      Drop => if b.st == "p" || b.st == "h" { b.st = "d" }
      AddIts => b.n += cause.n
      TellWas => b.m = had
      TellSum => b.m = self.sum(b.nr)
      Another =>
        self.books.push({
          nr: b.nr,
          k: b.k + 100L,
          next: Some(it),
          n: cause.n,
          first_n: cause.n,
          m: 0L,
          st: "p",
          was: "",
          here: "",
          gone: false,
        })
    }
  }
  match finds {
    NextNumber | ItsNumber => {
      let k = if finds is NextNumber { cause.k + 1L } else { cause.n }
      if self.there().iter().find_first(b => b.nr == cause.nr && b.k == k)
        is Some(b) {
        body(b)
      }
    }
    Led => if cause.next is Some(at) { body(self.books[at]) }
    Itself => body(cause)
    Lesser(order) => {
      let all = self.there().filter(b => b.nr == cause.nr)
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
fn Shelves::copy(self : Shelves) -> Shelves {
  {
    ..self,
    books: self.books.map(b => { ..b, nr: b.nr, }),
    most: self.most.copy(),
  }
}

///|
fn Shelves::text(self : Shelves) -> String {
  let books = self.there()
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
/// More orders than are gone through.
const TOO_MANY : String = "too many orders"

///|
/// What is done to the shelves, one thing after the other.
type Steps_ = Array[(Shelves) -> Unit raise Stops]

///|
/// What the next layer does: of a row only what it has come to, and was not before. What is said of a shelf
/// is done here. The first of the two come in this order, and so do the last ones where their turns are said,
/// after them. `None` where nothing is left to do.
fn Shelves::follows(self : Shelves) -> (Steps_, Steps_)? {
  let line = Array::makei(self.books.length(), i => i).filter(i => {
    !self.books[i].gone
  })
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
  let has = self.most.copy()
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
    return None
  }
  for one in [(made, 1_000_000L), (taken, 10_000L), (dropped, 100L)] {
    for i in one.0 {
      self.most[self.books[i].nr - 1] += one.1
    }
  }
  let first : Steps_ = []
  for i in taken {
    first.push(w => w.books[i].m += 10L)
  }
  for i in dropped {
    first.push(w => if w.books[i].next is Some(at) { w.books[at].n += 100L })
  }
  let last : Steps_ = []
  if self.after is Some((finds, does)) {
    let by = (i : Int32) => {
      match self.turn {
        ByWhatItHas(up) => {
          let n = has[self.books[i].nr - 1]
          if up {
            n
          } else {
            -n
          }
        }
        ByItsNumber(up) => if up { had[i] } else { -had[i] }
        ByShelf | Unsaid => 0L
      }
    }
    let taken = taken.mapi((at, i) => (by(i), at, i))
    taken.sort()
    for one in taken {
      let i = one.2
      last.push(w => w.then_does(finds, does, i, had[i]))
    }
  }
  Some((first, last))
}

///|
/// What comes of it, layer by layer. Where nothing is said of the last rule it is done at every place there is
/// among the others, and `out` has all that comes of that. `left`: how many orders may still be gone through.
fn Shelves::ends(
  self : Shelves,
  out : Map[String, Unit],
  left : Ref[Int32],
) -> Unit {
  guard self.follows() is Some((first, last)) else {
    let refused = self.leads_nowhere() || self.twice()
    out[if refused { "refused" } else { self.text() }] = ()
    left.val -= 1
    return
  }
  // What `first` has comes in this order; one of the others may come at any place.
  fn go(w : Shelves, at : Int32, rest : Array[Int32]) -> Unit {
    if left.val <= 0 {
      out[TOO_MANY] = ()
      return
    }
    if at == first.length() && rest is [] {
      w.ends(out, left)
      return
    }
    let step = (does : (Shelves) -> Unit raise Stops, at : Int32, rest) => {
      let w = w.copy()
      try does(w) catch {
        Stops(why) => {
          out[why] = ()
          left.val -= 1
        }
      } noraise {
        _ => go(w, at, rest)
      }
    }
    if at < first.length() {
      step(first[at], at + 1, rest)
    }
    if self.turn is Unsaid || at == first.length() {
      for i in rest {
        step(last[i], at, rest.filter(j => j != i))
        if !(self.turn is Unsaid) {
          break
        }
      }
    }
  }

  go(self, 0, Array::makei(last.length(), i => i))
}

///|
/// One case, on both databases, and by hand as well.
async fn Case::is_(self : Case, name : String, expect : String) -> Unit {
  for set in [false, true] {
    let hand = self.by_hand(set)
    guard (expect == "needs an order" && hand.length() > 1) || hand == [expect] else {
      fail("\{name}: by hand it comes to \{@debug.to_string(hand)}")
    }
    on_both(name, expect, async fn(store) { self.by_engine(store, set) })
  }
}

///|
/// Rules that come to the same whoever is first. That is not told by the columns, so an order is asked for all the
/// same; and whichever way round it is said, it comes to `expect`.
async fn Case::whoever_is_first(
  self : Case,
  name : String,
  expect : String,
) -> Unit {
  for set in [false, true] {
    on_both("\{name}, nothing said", "needs an order", store => {
      self.by_engine(store, set)
    })
  }
  self.all_said().is_(name, expect)
  self.all_said(turned=true).is_("\{name}, turned", expect)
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
    (
      {
        ones,
        books,
        most: [2L, 2L],
        by,
        edit: None,
        few,
        after: None,
        turn: ByShelf,
      } : Case)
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
        All_(Here, ByNumber(true), Some(1), false, false),
        HeldIs(2L),
        { n: Some(LimOf), m: None, edit: false, move_: 1, },
        Some(1),
      ),
      {
        ..rule(Sure(Here, AsMost, Add_(2L)), NIs(1L), num(MostOfHere), Some(2)),
        new_: Some({ on: Some(Here), n: None, leads: ToFirst, }),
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
      finds: All_(Here, order, None, true, false),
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
        turn: ByShelf,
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
      finds: The(One, false),
      asks: Any_,
      deed: { n: Some(ByIt), m: None, edit: false, move_: 0, },
      new_: None,
      place: Some(0),
    }
    (
      {
        ones: [to_shelf(v, None), one, to_shelf(v, Some(1))],
        after: None,
        turn: ByShelf,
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
    case(NOfOne).by_engine(store, true)
  })
  case(ByIt).whoever_is_first(
    "the number that is told", "1 1 1 0 p, 2 2 0 0 p | 1, 3",
  )
}

///|
/// Which of two books a rule is about cannot be told beforehand, for that goes by a number which a rule before
/// changes; and it makes one that points at it.
async test "a new row points at the host, and which one that is cannot be told beforehand" {
  let sets : OnShelf = {
    finds: The(One, false),
    asks: Any_,
    deed: { n: Some(Is_(0L)), m: None, edit: false, move_: 0, },
    new_: None,
    place: Some(0),
  }
  let makes : OnShelf = {
    finds: The(Either(OneHas(3L)), false),
    asks: Any_,
    deed: { n: None, m: Some(Is_(2L)), edit: false, move_: 0, },
    new_: Some({ on: Some(Here), n: Some(KOf), leads: ToHost, }),
    place: Some(1),
  }
  let case : Case = {
    ones: [sets, makes],
    after: None,
    turn: ByShelf,
    books: [(1, 1L, 4L, 0L, "p", None), (1, 2L, 0L, 0L, "p", None)],
    most: [3L, 3L],
    by: 1L,
    edit: None,
    few: false,
  }
  case.is_(
    "it is the first by then", "1 1 0 2 p, 1 2 0 0 p, 1 21 1 0 p | 1000003, 3",
  )
}

///|
/// A row is new to every rule of the dispatch in which it has been made, and not to that alone which
/// has made it.
async test "a row that another rule has made is new to the one that finds it" {
  let makes : OnShelf = {
    finds: The(One, false),
    asks: Any_,
    deed: { n: Some(Is_(4L)), m: None, edit: false, move_: 0, },
    new_: Some({ on: None, n: Some(Is_(2L)), leads: Nowhere, }),
    place: Some(0),
  }
  let finds : OnShelf = {
    finds: All_(Here, ByNumber(true), None, false, false),
    asks: JustMade,
    deed: { n: Some(Is_(9L)), m: None, edit: false, move_: 0, },
    new_: None,
    place: Some(1),
  }
  let case : Case = {
    ones: [makes, finds],
    after: None,
    turn: ByShelf,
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

///|
/// A rule removes a book that the interaction names, and finds it by the shelf it stands on. Whoever
/// comes after it and does not ask for that book is not kept from what he does. Whoever does ask is
/// told that there is nothing to read; and where nothing is said of the two, he goes by what the book
/// was, and that is noted, also where he asks only for what never changes.
async test "a row that is named has been removed by one before" {
  let removes = (finds : Finds, place : Int32?) => {
    let deed : Deed_ = { n: None, m: None, edit: false, move_: 3, }
    let one : OnShelf = { finds, asks: Any_, deed, new_: None, place, }
    one
  }
  let sets = (on : AtShelf, v : Val, place : Int32?) => {
    let deed : Deed_ = { n: None, m: None, edit: false, move_: 0, }
    let one : OnShelf = {
      finds: Shelf_(on, v),
      asks: Any_,
      deed,
      new_: None,
      place,
    }
    one
  }
  let case = (ones : Array[OnShelf]) => {
    (
      {
        ones,
        after: None,
        turn: ByShelf,
        books: [(1, 1L, 4L, 0L, "p", None), (2, 2L, 0L, 0L, "p", None)],
        most: [3L, 3L],
        by: 1L,
        edit: None,
        few: false,
      } : Case)
  }
  for
    finds in [
      With(Of(One), Nr(1L), true),
      All_(Of(One), ByNumber(true), None, false, true),
    ] {
    case([removes(finds, Some(0)), sets(Here, ByIt, Some(1))]).is_(
      "the next does not ask for it", "2 2 0 0 p | 1, 3",
    )
    for one in [sets(Here, NOfOne, Some(1)), sets(Of(One), ByIt, Some(1))] {
      case([removes(finds, Some(0)), one]).is_(
        "the next asks for it", "read of a row that is gone",
      )
    }
    for one in [sets(Here, NOfOne, None), sets(Of(One), ByIt, None)] {
      on_both("nothing is said of the two", "needs an order", store => {
        case([removes(finds, None), one]).by_engine(store, true)
      })
    }
    // The one that asks for it comes first: then it is still there.
    for
      one in [
        (sets(Here, NOfOne, Some(0)), "2 2 0 0 p | 4, 3"),
        (sets(Of(One), ByIt, Some(0)), "2 2 0 0 p | 1, 3"),
      ] {
      case([removes(finds, Some(1)), one.0]).is_(
        "the one before asks for it",
        one.1,
      )
    }
    on_both("they have nothing to do with each other", "2 2 0 0 p | 1, 3", store => {
      case([removes(finds, None), sets(Here, ByIt, None)]).by_engine(
        store, true,
      )
    })
  }
}

///|
/// A book leads to another that is removed. That is refused if it is still there when all is done, and
/// not if it is removed as well, whoever of the two goes first.
async test "a row and what points at it may be removed by two rules" {
  let removes = (finds : Finds, place : Int32?) => {
    let deed : Deed_ = { n: None, m: None, edit: false, move_: 3, }
    let one : OnShelf = { finds, asks: Any_, deed, new_: None, place, }
    one
  }
  let case = (ones : Array[OnShelf]) => {
    (
      {
        ones,
        after: None,
        turn: ByShelf,
        books: [(1, 1L, 4L, 0L, "p", None), (2, 2L, 0L, 0L, "p", Some(0))],
        most: [3L, 3L],
        by: 1L,
        edit: None,
        few: false,
      } : Case)
  }
  let its = With(Of(One), Nr(1L), true)
  let leading = All_(Of(Two), ByNumber(true), None, false, true)
  case([removes(its, None), removes(leading, None)]).whoever_is_first(
    "both are removed", " | 3, 3",
  )
  case([removes(its, None)]).is_("the one that leads there stays", "refused")
  case([removes(leading, None)]).is_("only that one goes", "1 1 4 0 p | 3, 3")
}

///|
/// Two bring a book to the same: whoever is first, it comes to the same. It does not where what is written along with it
/// tells the other which book it is about, or what becomes of another book; and so where the other finds others by a
/// book that is removed. An order is asked for in all of these.
async test "doing the same to a row is no reason to say nothing where others are told by that row" {
  let deed = (n : Val?, move_ : Int32) => {
    ({ n, m: None, edit: false, move_, } : Deed_)
  }
  let is_ = async fn(
    name : String,
    finds : Finds,
    asks : Asks_,
    deed : Deed_,
    expect : String,
  ) {
    let one = (finds : Finds, asks : Asks_) => {
      ({ finds, asks, deed, new_: None, place: None, } : OnShelf)
    }
    let case : Case = {
      ones: [one(The(One, false), Any_), one(finds, asks)],
      after: None,
      turn: ByShelf,
      books: [(1, 1L, 0L, 0L, "p", None), (1, 2L, 4L, 1L, "p", None)],
      most: [1L, 1L],
      by: 1L,
      edit: None,
      few: true,
    }
    if expect == "needs an order" {
      case.is_(name, expect)
    } else {
      case.whoever_is_first(name, expect)
    }
  }
  let drop = deed(Some(Is_(3L)), 2)
  let all = (on : AtShelf) => All_(on, ByNumber(true), None, false, false)
  is_(
    "the same book",
    The(One, false),
    Any_,
    drop,
    "1 1 3 0 d, 1 2 4 1 p | 101, 1",
  )
  is_(
    "which one it is",
    The(Either(OneHas(3L)), false),
    Any_,
    drop,
    "needs an order",
  )
  is_(
    "whether the other is dropped too, which has its turn before it",
    All_(Here, ByNumber(false), None, false, false),
    Told(OneHas(3L)),
    drop,
    "needs an order",
  )
  is_(
    "all that stand there",
    all(Here),
    Any_,
    drop,
    "1 1 3 0 d, 1 2 3 1 d | 201, 1",
  )
  is_(
    "the same, removed",
    The(One, false),
    Any_,
    deed(None, 3),
    "1 2 4 1 p | 1, 1",
  )
  is_(
    "all that stand where the one that is removed stands",
    all(Of(One)),
    Any_,
    deed(None, 3),
    "needs an order",
  )
}

///|
/// A rule makes sure of a book, and a new one would get the number of another, which has been removed before.
/// Where the book is there, nobody asks for that number.
async test "what a row would be born with is asked for only where one is made" {
  let case = (third : Int32) => {
    (
      {
        ones: [
          {
            finds: The(One, false),
            asks: Any_,
            deed: { n: None, m: None, edit: false, move_: 3, },
            new_: None,
            place: Some(0),
          },
          {
            finds: Sure(Here, Nr(3L), NOfOne),
            asks: Any_,
            deed: { n: Some(Add_(1L)), m: None, edit: false, move_: 0, },
            new_: None,
            place: Some(1),
          },
        ],
        after: None,
        turn: ByShelf,
        books: [
          (1, 1L, 2L, 0L, "p", None),
          (2, 2L, 3L, 2L, "p", None),
          (third, 3L, 0L, 1L, "p", None),
        ],
        most: [2L, 2L],
        by: 1L,
        edit: None,
        few: false,
      } : Case)
  }
  case(1).is_("it is there", "1 3 1 1 p, 2 2 3 2 p | 2, 2")
  case(2).is_("it has to be made", "read of a row that is gone")
}

///|
/// A rule makes sure of a book, and writes the total of the shelf into it where its number is less than two.
/// Another makes a book on that shelf. Where the new one is given two, nobody reads the total, and it is the same
/// whoever is first.
async test "a new row to which nothing is done reads nothing" {
  let case = (given : Int64) => {
    (
      {
        ones: [
          {
            finds: All_(Of(Two), AnyOrder, None, false, false),
            asks: Any_,
            deed: { n: Some(FirstOf), m: None, edit: false, move_: 0, },
            new_: Some({ on: Some(Of(One)), n: None, leads: ToFirst, }),
            place: None,
          },
          {
            finds: Sure(Of(One), Nr(3L), Is_(given)),
            asks: NIs(2L),
            deed: { n: Some(Is_(0L)), m: Some(SumOf), edit: false, move_: 0, },
            new_: None,
            place: None,
          },
        ],
        after: None,
        turn: ByShelf,
        books: [(1, 1L, 4L, 0L, "p", None), (2, 2L, 1L, 0L, "h", None)],
        most: [2L, 2L],
        by: 1L,
        edit: None,
        few: false,
      } : Case)
  }
  case(2).whoever_is_first(
    "it is given two", "1 1 4 0 p, 1 3 2 0 p, 1 1002 1 0 p, 2 2 1 0 h | 2000002, 2",
  )
  case(1).is_("it is given one", "needs an order")
}
