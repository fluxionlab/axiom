///|
/// What a rule writes into one column of a row it gives birth to, or of the row it is about.
#derive(Eq, Debug)
pub(all) struct CellPlan {
  column : String
  value : Ast
  /// Why this value may go under the name of somebody else, or may look like a copy of what is
  /// another's; empty where the author said nothing.
  even_if : Array[String]
  /// Said where the column may have become something else since this value was read, and that is to be lost.
  over : OverPlan?
}

///|
/// What came between is lost, and it is meant to be. `why` may be left out.
#derive(Eq, Debug)
pub(all) struct OverPlan {
  why : String?
}

///|
/// The row a rule is about.
#derive(Eq, Debug)
pub(all) enum FindPlan {
  ById(Ast, missing~ : ThenPlan?)
  ByMaybe(Ast, none~ : ThenPlan, missing~ : ThenPlan?)
  /// `key` is the place in the keys of the entity; -1 where it has no such key, which is refused.
  ByKey(key~ : Int32, Array[CellPlan], missing~ : ThenPlan)
  /// The row with this key, or a new one.
  OrBorn(key~ : Int32, Array[CellPlan], rest~ : Array[CellPlan])
  /// The row that caused the rule.
  OwnRow
}

///|
#derive(Eq, Debug)
pub(all) enum OrderedPlan {
  /// Which first: the columns, and whether from the least to the greatest. The id comes last.
  By(Array[(String, Bool)])
  /// It comes to the same whichever is first, and why.
  AnyOrder(String)
  Unsaid
}

///|
#derive(Eq, Debug)
pub(all) enum ShutPlan {
  /// While this holds no row may come in after the sweep: `Host` is the row that comes in,
  /// `Event` the anchor.
  Closed(Ast, RefusalPlan)
  StillOpen(String)
  Unsaid
}

///|
/// All the rows that point at one, the anchor.
#derive(Eq, Debug)
pub(all) struct EachPlan {
  /// The reference by which they belong together.
  within : String
  /// The entity of the anchor, and its id.
  anchor : String
  of : Ast
  /// Not said where the anchor is there for certain.
  missing : RefusalPlan?
  if_none : RefusalPlan?
  where_ : Ast
  order : OrderedPlan
  /// The entity whose pen gave this order. None where it was not given by one.
  order_from : String?
  take : Int32?
  /// Rows born in this dispatch count too; not said, they do.
  with_new : Bool?
  shut : ShutPlan
}

///|
#derive(Eq, Debug)
pub(all) enum HostPlan {
  At(FindPlan)
  Each(EachPlan)
}

///|
#derive(Eq, Debug)
pub(all) enum GuardPlan {
  Always
  When(Ast)
  /// A function of the application judges two values. It is found among the code by `CodeKey`.
  /// `called`: the name it was given, for the listing.
  Judged(CodeKey, Ast, Ast, called~ : String)
  Otherwise
}

///|
#derive(Eq, Debug)
pub(all) enum EffectPlan {
  Set(CellPlan)
  /// Where the payload gives it.
  SetIfGiven(CellPlan)
  Moves(
    column~ : String,
    from~ : Array[String],
    to~ : String,
    or_refuse~ : RefusalPlan?,
  )
  Remove
  Born(entity~ : String, Array[CellPlan])
  /// The new version of the row the decision gave is written over the old one.
  Rewrite(Array[String])
}

///|
#derive(Eq, Debug)
pub(all) enum ThenPlan {
  Apply(Array[EffectPlan])
  Refuse(RefusalPlan)
  Skip(String?)
}

///|
#derive(Eq, Debug)
pub(all) struct ArmPlan {
  if_ : GuardPlan
  then : ThenPlan
}

///|
/// One rule: which row or rows of which entity, and what becomes of them. The first arm that holds
/// is the one that is done.
#derive(Eq, Debug)
pub(all) struct StepPlan {
  /// What errors, the listing and the change log call it. No two of an application are the same.
  name : String
  entity : String
  host : HostPlan
  arms : Array[ArmPlan]
  /// Which goes first where several meet within a layer. None where nothing was said. Where exactly one pen
  /// has given a turn this is that one, until all that asks it goes by `turns`.
  line : LinePlan?
  /// The same, by the pen that has given it: one for each, the innermost first.
  turns : Array[TurnPlan]
}

///|
/// Its place among the rules that meet: the number first, then these columns of what has caused it,
/// each from the least to the greatest or the other way.
#derive(Eq, Debug)
pub(all) struct LinePlan {
  place : Int32
  by : Array[(Ast, Bool)]
}

///|
/// A turn, and the entity whose pen gave it. Two are compared only where the same pen gave both: what one
/// owner calls the second says nothing beside what another calls the first.
#derive(Eq, Debug)
pub(all) struct TurnPlan {
  pen : String
  line : LinePlan
}

///|
/// The pen of nobody in particular, for as long as a rule itself can say when it comes: it has a say in everything.
pub const ANYBODY : String = ""

///|
/// The turn this pen has given it.
pub fn StepPlan::turn_of(self : StepPlan, pen : String) -> LinePlan? {
  for turn in self.turns {
    if turn.pen == pen {
      return Some(turn.line)
    }
  }
  None
}

///|
/// What causes rules, inside a dispatch.
#derive(Eq, Debug)
pub(all) enum SourcePlan {
  Born(String)
  Enters(entity~ : String, column~ : String, state~ : String)
}

///|
#derive(Eq, Debug)
pub(all) struct WirePlan {
  on : SourcePlan
  steps : Array[StepPlan]
  /// The rules of these causes are done first.
  after : Array[SourcePlan]
}

///|
/// Where the code of the application is found that no plan can hold: a function has no equal.
#derive(Eq, Hash, Debug)
pub(all) enum CodeKey {
  Decide(String)
  /// The name of the rule, and which of its arms.
  Judge(String, Int32)
}
