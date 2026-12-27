///|
/// At most one row with these values, at any moment, among all rows or among those in some states.
#derive(Eq, Debug)
pub(all) struct KeyPlan {
  columns : Array[String]
  /// The column of the state, and the states in which it holds.
  while_ : (String, Array[String])?
  or_refuse : RefusalPlan
  /// Whoever gives birth to the same row again is given the one there is.
  replays : Bool
  /// The columns of it that are handed back too.
  gives_back : Array[String]
  /// The two columns are a pair, whichever comes first.
  pair : Bool
  /// What a row that is a pair with itself is refused with.
  itself : RefusalPlan?
}

///|
/// Whether a row with these cells is in one of the states in which the key holds.
pub fn KeyPlan::holds_in(self : KeyPlan, cells : Cells) -> Bool {
  match self.while_ {
    None => true
    Some((column, states)) =>
      cells.get(column) is Some(Text(s)) && states.contains(s)
  }
}

///|
/// Has to hold of every row that enters the state, when the dispatch is over.
#derive(Eq, Debug)
pub(all) struct GatePlan {
  column : String
  state : String
  cond : Ast
  or_refuse : RefusalPlan
}

///|
/// Has to hold of the row whenever a dispatch is over.
#derive(Eq, Debug)
pub(all) struct CheckPlan {
  cond : Ast
  or_refuse : RefusalPlan
}

///|
/// No two rows with the same values in `columns` overlap: each lasts from the one moment up to the
/// other, which is no part of it. Without the first it began before everything, without the second it
/// never ends. One that ends where it begins takes up nothing, and one that ends before that is refused.
#derive(Eq, Debug)
pub(all) struct ApartPlan {
  /// A row without a value in one of these overlaps with none.
  columns : Array[String]
  from : String
  until : String
  /// The column of the state, and the states in which a row counts.
  while_ : (String, Array[String])?
  or_refuse : RefusalPlan
}

///|
#derive(Eq, Debug)
pub(all) enum OnRemove {
  Refuse
  RemoveToo
}

///|
/// References of which exactly one is there, or with `may_be_none` at most one.
#derive(Eq, Debug)
pub(all) struct OneOfPlan {
  columns : Array[String]
  may_be_none : Bool
}

///|
/// What an entity is held to, beside its columns.
#derive(Eq, Debug)
pub(all) struct LimitsPlan {
  entity : String
  keys : Array[KeyPlan]
  gates : Array[GatePlan]
  checks : Array[CheckPlan]
  aparts : Array[ApartPlan]
  one_of : Array[OneOfPlan]
  /// What happens to the row when the one a reference points at is removed; `Refuse` if not here.
  on_remove : Map[String, OnRemove]
  /// Numbers counted within a group: the column, and the columns that make the group.
  sequences : Array[(String, Array[String])]
}

///|
/// The rows of an entity that point at one and for which something holds, asked about as a set:
/// whether there is none, or how many.
#derive(Eq, Debug)
pub(all) struct SetPlan {
  entity : String
  within : String
  /// The id they point at.
  of : Ast
  /// `Line` is the row of the set.
  where_ : Ast
}

///|
#derive(Eq, Debug)
pub(all) enum FormulaPlan {
  Count
  Sum(Ast)
  /// The value from the row that is the last by this order, the id last of all.
  Latest(value~ : Ast, by~ : Ast)
  Earliest(value~ : Ast, by~ : Ast)
  /// The column of the row above. It is not stored: whoever asks for it reads the row above.
  Lookup(Path)
}

///|
/// Which rows a column is computed from.
#derive(Eq, Debug)
pub(all) enum GroupPlan {
  /// Those that point with this column at the row that has it.
  Refers(String)
  /// Those that have in each of these columns what that one has in the column named beside it, which together are a
  /// key of it. One without a value in one of them is of none.
  Alike(Array[(String, String)])
}

///|
/// A column computed from other rows.
#derive(Eq, Debug)
pub(all) struct DerivedPlan {
  entity : String
  column : String
  formula : FormulaPlan
  /// The rows it is computed from: the entity, and what tells to which row with the column each belongs. Each is
  /// `Line` in the formula and in `where_`. Of a `Lookup`, the row the value stands in, and the first
  /// reference on the way there.
  source : String
  by : GroupPlan
  where_ : Ast
}
