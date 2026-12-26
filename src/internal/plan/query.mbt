///|
/// Who may see which rows of an entity, and which of their columns.
#derive(Eq, Debug)
pub(all) struct PolicyPlan {
  name : String
  entity : String
  who : WhoPlan
  /// `Line` is the row, and what is asked of the caller is asked of `who`.
  where_ : Ast
  shows : Array[SeePlan]
  /// Only for whoever has the value already: a query under this policy has to ask that each of these
  /// is equal to an argument that is always given.
  only_by : Array[Path]
  /// It is there to leave rows out. Nothing is seen by it, and it stands only where a query or a
  /// policy says that there is no such row.
  only_to_exclude : Bool
}

///|
/// A column a policy shows: of the row itself, or of one its references lead to.
#derive(Eq, Debug)
pub(all) struct SeePlan {
  path : Path
  /// Why it is shown although the policies of the entity it is a column of may hide that row.
  even_if_hidden : String?
}

///|
/// What a query is given.
#derive(Eq, Debug)
pub(all) struct ArgPlan {
  name : String
  /// It may be left out where the type is an optional one, and that has to be said each time.
  ty : TypePlan
  /// Of an id, or of a list of ids: he has to see every row they name by one of these policies, or
  /// all he is told is that there is none. None: they may be anybody's, and what comes back goes by
  /// the policies of the query all the same.
  visible_by : Array[PolicyPlan]?
}

///|
/// What a query hands over, by the name it gives it.
#derive(Eq, Debug)
pub(all) struct ShowPlan {
  name : String
  what : ShowWhat
}

///|
#derive(Eq, Debug)
pub(all) enum ShowWhat {
  /// The id of the row.
  Id
  /// Which version of the row it is, by `version_text`; or that of the row this reference leads to,
  /// which is null where there is none.
  Version(Path?)
  /// `if_visible`: only some of the policies show it, so he is told whether he may see it. Where it
  /// is not set every policy does, which is checked when the application is opened.
  Column(Path, if_visible~ : Bool)
  /// Worked out from what he may see.
  Told(Ast, TypePlan)
}

///|
#derive(Eq, Debug)
pub(all) struct SortPlan {
  by : Ast
  desc : Bool
}

///|
/// In which order the rows come. The id is always the last thing they are ordered by.
#derive(Eq, Debug)
pub(all) enum OrderPlan {
  Sorted(Array[SortPlan])
  /// The caller chooses by this argument: each value it can have, and the order that goes with it.
  Chosen(String, Array[(String, Array[SortPlan])])
  /// The nearest to a point. `may_miss`: found by an index that may leave out some that are nearer.
  Nearest(Ast, to~ : Ast, may_miss~ : Bool)
}

///|
/// The only way data gets out. `Line` is a row of `entity`.
#derive(Eq, Debug)
pub(all) struct QueryPlan {
  name : String
  entity : String
  /// A row that one of them lets through is there; what is seen of it is what those that let it
  /// through show, taken together.
  under : Array[PolicyPlan]
  args : Array[ArgPlan]
  shows : Array[ShowPlan]
  where_ : Ast
  order : OrderPlan
  at_most : Int32
  /// Every row it hands over is put on record, not only the columns that are always.
  on_record : Bool
}

///|
/// Waits until the one row of a query has come to something.
#derive(Eq, Debug)
pub(all) struct WaitPlan {
  name : String
  query : QueryPlan
  /// `Line` is the row as the query hands it over: a column of it is the name of a show, so he can
  /// wait for nothing he does not see.
  until : Ast
}
