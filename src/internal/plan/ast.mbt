///|
/// A value written into a declaration.
#derive(Eq, Debug)
pub(all) enum Lit {
  NoValue
  Text(String)
  Int(Int64)
  Bool(Bool)
  /// Milliseconds.
  Span(Int64)
  /// The number without its point, and the digits after it.
  Decimal(Int64, Int32)
  /// One of the values of a choice or a state.
  Choice(String)
  /// A list with nothing in it, of whatever the column holds.
  Empty
  /// Later than any moment.
  Forever
  /// A value no other of these can tell, and its type: a moment, an id, a list. A secret and personal
  /// data are always told so, for the listing does not repeat them.
  Of(TypePlan, Value)
}

///|
/// JSON in the code that cannot be written, so that the application is not opened: what JSON has to be
/// here, and how this one looks. What is written is always a text.
pub fn Lit::no_json(wanted~ : String, looks~ : String) -> Lit {
  Of(Json, Many([Text(wanted), Text(looks)]))
}

///|
/// What `no_json` was told: what is wanted, and how this one looks.
pub fn Lit::why_no_json(self : Lit) -> (String, String)? {
  if self is Of(Json, Many([Text(wanted), Text(looks)])) {
    Some((wanted, looks))
  } else {
    None
  }
}

///|
/// Which way a division that does not come out even goes.
#derive(Eq, Debug)
pub(all) enum Round {
  Down
  Up
  HalfEven
}

///|
#derive(Eq, Debug)
pub(all) enum Op {
  Add
  Sub
  /// By a whole number.
  Times
  /// By a whole number; the third part is the result where that is zero.
  Over(Round)
  /// A moment and a length of time after it.
  Later
  /// The length of time from the second moment to the first.
  Since
  Less
  AtMost
  Equal
  /// The first is one of the others. Where the only other one is an argument with a list, it is one of
  /// that list.
  In
  Contains
  And
  Or
  Not
  IsNone
  /// `Known(b)` of an optional value and a condition on it: `b` where there is no value, the
  /// condition where there is.
  Known(Bool)
  /// The same of personal data: what counts where it is erased.
  UnlessErased(Bool)
  /// The value of an optional one, in the condition of `Known`.
  There
  /// The value of personal data, in the second part of `UnlessErased` and of `Inside`.
  Opened
  /// Of personal data and what its value becomes: that, and erased where it was erased.
  Inside
  OrElse
  OrErased
  /// `[Cell(Line, _), other]`: a column that only some of the policies show, and what it counts as in
  /// a row he sees by none of those. Only a query has it.
  OrHidden
  /// What a payload says a column shall become, or what it is now where the payload says nothing.
  OrKeep
  If
  /// With the key of this name. Of none there is none; of what is erased there is no answer.
  Digest(String)
  /// Of a moment and a time zone: the day it is there, the day of the week, the minute of that day.
  /// Only the kernel works these out, never the database.
  DateOf
  WeekdayOf
  MinuteOfDay
  /// Of a day, a minute of it and a time zone: the moment it is there.
  MomentOf
  /// Of a day and a number: the day so many days after it. Not `Add`, for the day of `Forever` stays
  /// what it is.
  DaysAfter
}

///|
/// An expression with its types taken off. The checks, the listing, the evaluator and the printers
/// of SQL see all of it.
#derive(Eq, Debug)
pub(all) enum Ast {
  Cell(Row, Path)
  IdOf(Row)
  /// A column of the caller.
  Mine(Path)
  MineId
  /// What the credentials say of him; none where they do not say it.
  Claim(String, TypePlan)
  /// Whether the caller of this kind whose row has this id still counts: all of `counted_by` holds.
  IsLive(WhoPlan, Ast)
  Lit(Lit)
  /// The moment it is done, one for the whole dispatch.
  Now
  Apply(Op, Array[Ast])
  /// A condition with a name, said of a row.
  Held(HeldPlan)
  /// An argument of a query, or an item of a payload, by its name. The condition, the order and the
  /// shows of that query have it, and the check of whose row the payload names: neither a policy nor a
  /// rule.
  Arg(String, TypePlan)
  /// A condition that goes by this argument, which may be left out. Where it is, the condition counts
  /// as not written, under `And`, `Or` and `Not` alike. Only a query has it.
  IfGiven(String, Ast)
  /// What there is in another table. Policies and queries have it, and the check of whose row a payload
  /// names. A rule, a limit, a named condition and `live` cannot say it, for what it reads is not
  /// locked; whoever computes one of those meets it only by an error of the kernel.
  Beside(BesidePlan)
  /// The same as `Now`, where it is said to be meant however late it is done, and why.
  EvenLate(String)
  /// The moment what is being done was received: where another system tells of it, some time may have
  /// gone by. `Now` where nothing was.
  Received
  /// A value the application was given when it was opened.
  Setting(String, TypePlan)
  /// A column of what the other side has answered.
  Answer(String, TypePlan)
  /// Whether the row was born in this dispatch.
  Newborn(Row)
  /// How many rows there are in the set, counted under the lock on its anchor.
  HowMany(SetPlan)
}

///|
/// What is asked of the rows of another table.
#derive(Eq, Debug)
pub(all) enum Asked {
  /// Whether there is one.
  There
  HowMany
}

///|
/// The rows of another table that are asked about together.
#derive(Eq, Debug)
pub(all) struct BesidePlan {
  asked : Asked
  entity : String
  /// The entity as the author had it in hand, where he had: it has to be the one that is declared.
  used : EntityPlan?
  /// By which name `where_` speaks of a row there: `Row::Beside(number)`. The innermost is 0, and
  /// one around another has a greater number.
  number : Int32
  /// The policies by which a row there is seen, whole, as a policy is had only by its value. One that
  /// is no use to the caller shows no row. None: every row counts, which only a policy may say.
  under : Array[PolicyPlan]?
  /// The row is the one this reference of `Line` points at, which is what `visible_at` says. It
  /// stands in `where_` as well.
  at : Path?
  where_ : Ast
}

///|
#derive(Eq, Debug)
pub(all) struct HeldPlan {
  name : String
  /// The entity it is about.
  of : String
  /// The row it is said of, and the references walked from there.
  on : Row
  at : Array[Hop]
  /// As it was declared: about `Host`.
  body : Ast
}

///|
/// The parts right under it. Every kind of node is written here, so that a new one cannot be passed
/// over by what goes through an expression.
pub fn Ast::parts(self : Ast) -> Array[Ast] {
  match self {
    Cell(_, _)
    | IdOf(_)
    | Mine(_)
    | MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | Arg(_, _)
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_) => []
    IsLive(_, id) => [id]
    Apply(_, parts) => parts
    Held(h) => [h.body]
    IfGiven(_, x) => [x]
    Beside(b) => [b.where_]
    HowMany(set) => [set.of, set.where_]
  }
}

///|
/// Visits it and every part of it, the conditions with a name included. What `is_live` asks of
/// somebody is not a part of it, and neither is what the policies ask by which another table is seen.
pub fn Ast::walk(self : Ast, visit : (Ast) -> Unit) -> Unit {
  visit(self)
  self.parts().each(p => p.walk(visit))
}

///|
/// The highest number of a `Beside` in it; -1 where there is none.
pub fn Ast::highest(self : Ast) -> Int32 {
  let mut most = -1
  self.walk(x => if x is Beside(b) && b.number > most { most = b.number })
  most
}

///|
/// The same, the rows of other tables numbered from 1 on in the order they are written: numbers that
/// only keep one row apart from another say nothing to a reader.
pub fn Ast::numbered(self : Ast) -> Ast {
  let mut last = 0
  fn go(x : Ast, now : Map[Int32, Int32]) -> Ast {
    let row = (r : Row) => {
      match r {
        Beside(n) => Row::Beside(now.get(n).unwrap_or(n))
        r => r
      }
    }
    match x {
      Cell(r, path) => Cell(row(r), path)
      IdOf(r) => IdOf(row(r))
      IsLive(who, id) => IsLive(who, go(id, now))
      Apply(op, parts) => Apply(op, parts.map(p => go(p, now)))
      Held(h) => Held({ ..h, on: row(h.on), })
      IfGiven(name, y) => IfGiven(name, go(y, now))
      Beside(b) => {
        last += 1
        let number = last
        let now = now.copy()
        now[b.number] = number
        Beside({ ..b, number, where_: go(b.where_, now), })
      }
      Newborn(r) => Newborn(row(r))
      HowMany(set) =>
        HowMany({ ..set, of: go(set.of, now), where_: go(set.where_, now), })
      Mine(_)
      | MineId
      | Claim(_, _)
      | Lit(_)
      | Now
      | Arg(_, _)
      | EvenLate(_)
      | Received
      | Setting(_, _)
      | Answer(_, _) => x
    }
  }

  go(self, Map([]))
}
