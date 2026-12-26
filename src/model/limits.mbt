///|
/// Columns that no two rows of `E` have all the same.
pub struct Key[E] {
  priv plan : @plan.KeyPlan
}

///|
/// Some of the states of an entity.
pub struct InStates[E] {
  priv column : String
  priv states : Array[String]
}

///|
pub fn[E, S : State] Field::in_(
  self : Field[E, S, Staged],
  states : Array[S],
) -> InStates[E] {
  { column: self.name, states: states.map(s => Choice::text(s)), }
}

///|
fn[E] InStates::plan(self : InStates[E]) -> (String, Array[String]) {
  (self.column, self.states)
}

///|
/// Whoever would make the second row is answered with `or_refuse`.
///
/// `while_`: only among the rows in these states. `replays`: a row with the same key and the same
/// content is the same thing told again, and the one that is there is handed back, by its id alone;
/// `gives_back` names the columns that are handed back too, where the caller may see them and nothing
/// was written. Another content is refused all the same.
pub fn[E] key(
  columns : Array[Col[E]],
  while_? : InStates[E],
  replays~ : Bool = false,
  gives_back~ : Array[Col[E]] = [],
  or_refuse~ : Refusal,
) -> Key[E] {
  {
    plan: {
      columns: columns.map(c => c.name),
      while_: while_.map(w => w.plan()),
      or_refuse: or_refuse.plan,
      replays,
      gives_back: gives_back.map(c => c.name),
      pair: false,
      itself: None,
    },
  }
}

///|
/// Whether a row may be a pair with itself.
pub(all) enum Itself {
  Allowed
  RefusedAs(Refusal)
}

///|
/// At most one row for each two, whichever of them comes first: (a, b) and (b, a) are the same pair.
pub fn[E, X, K1 : Groups, K2 : Groups] pair_key(
  a : Field[E, Id[X], K1],
  b : Field[E, Id[X], K2],
  itself~ : Itself,
  while_? : InStates[E],
  replays~ : Bool = false,
  gives_back~ : Array[Col[E]] = [],
  or_refuse~ : Refusal,
) -> Key[E] {
  {
    plan: {
      columns: [a.name, b.name],
      while_: while_.map(w => w.plan()),
      or_refuse: or_refuse.plan,
      replays,
      gives_back: gives_back.map(c => c.name),
      pair: true,
      itself: if itself is RefusedAs(r) {
        Some(r.plan)
      } else {
        None
      },
    },
  }
}

///|
/// What has to hold whenever a row comes into a state.
pub struct Gate[E] {
  priv plan : @plan.GatePlan
}

///|
/// Whichever rule or decision brings a row into `state`, being born in it included, this holds when the
/// dispatch is over, or all of it is undone. What becomes of it later is not asked.
pub fn[E, S : State] gate(
  column : Field[E, S, Staged],
  state : S,
  cond : (Host[E, Plain]) -> Expr[E, Plain, Bool],
  or_refuse~ : Refusal,
) -> Gate[E] {
  {
    plan: {
      column: column.name,
      state: Choice::text(state),
      cond: cond({ unit: (), }).ast,
      or_refuse: or_refuse.plan,
    },
  }
}

///|
/// What holds among the columns of a row at any time, or among the items of a payload.
///
/// A row is asked when it is written. So that it holds ever after, a check of a row goes by the columns of the
/// row itself and by what never changes of the rows it refers to. An application is not opened in which one
/// goes by anything else: what time it is, a setting, whether somebody else still counts, a column above that
/// changes. Whether the row itself still counts as somebody may be asked, as long as that goes by no more than
/// the check may. What only has to hold when the row is written is asked in the rule that writes it. Where that
/// is to hold ever after, the rule that changes the column above asks as well.
pub struct Check[E] {
  priv plan : @plan.CheckPlan
}

///|
pub fn[E] check(
  cond : (Host[E, Plain]) -> Expr[E, Plain, Bool],
  or_refuse~ : Refusal,
) -> Check[E] {
  { plan: { cond: cond({ unit: (), }).ast, or_refuse: or_refuse.plan, }, }
}

///|
/// Rows of `E` of which no two that belong together overlap in time.
pub struct Apart[E] {
  priv plan : @plan.ApartPlan
}

///|
/// Where a row begins or ends, for `no_overlap`: a moment, a day or a number. Where it may be empty, a row
/// without it has no such end.
pub trait Bound {}

///|
pub impl Bound for Time

///|
pub impl Bound for Date

///|
pub impl Bound for Int64

///|
pub impl[T : Bound] Bound for T?

///|
/// No two rows with the same values in `columns` overlap, when a dispatch is over: within one, a row may
/// come where another still is that goes away. Whoever would make two overlap is answered with
/// `or_refuse`, whichever rule or decision it comes from.
///
/// A row lasts from `from` up to `until`, and `until` is no part of it: one may begin where another ends.
/// Without `from` it began before everything, without `until` it never ends. One that ends where it
/// begins takes up nothing and is in nobody's way; whoever does not want such a row says so in `checks`.
/// One that ends before it begins is refused as well. A row without a value in one of `columns`, or in
/// a state that is not in `while_`, does not count.
///
/// A dispatch that breaks several things at once is told one of them, and the same whatever the database:
/// first what is in `checks`, then the keys, then these. Of these it is told first of a row that ends before
/// it begins, and then of two that overlap; of each kind by the first that is declared, the entities in
/// the order of their modules.
///
/// This is for what must never be. What should only be pointed out, and is taken all the same, is no
/// `no_overlap`: count the rows that overlap in a decision and hand the number over.
pub fn[E, A : Bound, B : Bound, K : Stored, L : Stored] no_overlap(
  columns : Array[Col[E]],
  from~ : Field[E, A, K],
  until~ : Field[E, B, L],
  while_? : InStates[E],
  or_refuse~ : Refusal,
) -> Apart[E] {
  {
    plan: {
      columns: columns.map(c => c.name),
      from: from.name,
      until: until.name,
      while_: while_.map(w => w.plan()),
      or_refuse: or_refuse.plan,
    },
  }
}

///|
/// Which of the keys has exactly these columns, in any order, and holds in the same states; -1 where
/// none has.
fn @plan.LimitsPlan::key_of(
  self : @plan.LimitsPlan,
  columns : Array[String],
  while_ : (String, Array[String])?,
) -> Int32 {
  let same = (a : Array[String], b : Array[String]) => {
    a.length() == b.length() &&
    a.iter().all(x => b.contains(x)) &&
    b.iter().all(x => a.contains(x))
  }
  for i, k in self.keys {
    let states = match (k.while_, while_) {
      (None, None) => true
      (Some((c, xs)), Some((d, ys))) => c == d && same(xs, ys)
      _ => false
    }
    if states && same(k.columns, columns) {
      return i
    }
  }
  -1
}
