///|
/// Who may see which rows of an entity, and which of their columns.
#derive(Eq, Debug)
pub(all) struct PolicyPlan {
  name : String
  entity : String
  who : WhoPlan
  /// `Line` is the row.
  where_ : Ast
  shows : Array[String]
  /// It only takes away: the rows it holds for are shown to nobody by another policy.
  hides : Bool
  /// The items a query has to be given for it to apply.
  args : Array[ItemPlan]
}

///|
#derive(Eq, Debug)
pub(all) enum ShowPlan {
  Value(Path)
  /// Told apart whether there is none or he may not see it.
  IfVisible(Path)
  /// How many rows of another query point at the row, or whether there is one.
  Tells(name~ : String, Ast)
}

///|
#derive(Eq, Debug)
pub(all) struct QueryPlan {
  name : String
  entity : String
  who : WhoPlan
  /// The policies it goes by.
  under : Array[String]
  args : Array[ItemPlan]
  shows : Array[ShowPlan]
  where_ : Ast
  order : Array[(Ast, Bool)]
  at_most : Int32
  /// What the record of a look says it was for.
  on_record : String?
  stale_ok : String?
}
