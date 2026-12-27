///|
/// Where the value of a column comes from.
#derive(Eq, Debug)
pub(all) enum How {
  Fixed
  Link
  Mutable
  /// Born with this value, whoever makes the row; or, when the column does not take it, what it takes.
  Kept(Result[Value, String])
  State(StatePlan)
  /// The caller of this kind that made the row.
  Caller(String)
  /// Counted by the kernel; within what is said in `LimitsPlan::sequences`.
  Sequence
  /// Computed; how is said apart from the entity.
  Derived
}

///|
/// A graph of states, each with the text it is stored as.
#derive(Eq, Debug)
pub(all) struct StatePlan {
  all : Array[String]
  born : Array[String]
  /// Where each state goes on to.
  next : Array[(String, Array[String])]
  /// Entering one of these erases the person the row stands for.
  erases : Array[String]
  /// `erases` was written, be it for no state at all.
  said_erases : Bool
}

///|
/// The states a row can come to be in, those it can be born in first.
pub fn StatePlan::reachable(self : StatePlan) -> Array[String] {
  let there : Array[String] = []
  for s in self.born {
    if !there.contains(s) {
      there.push(s)
    }
  }
  let mut i = 0
  while i < there.length() {
    for edge in self.next {
      if edge.0 == there[i] {
        for s in edge.1 {
          if !there.contains(s) {
            there.push(s)
          }
        }
      }
    }
    i += 1
  }
  there
}

///|
/// Those a row can come to be in that `all` leaves out.
pub fn StatePlan::unlisted(self : StatePlan) -> Array[String] {
  self.reachable().filter(s => !self.all.contains(s))
}

///|
/// Whose a value is, or who else may see it.
#derive(Eq, Debug)
pub(all) struct OwnerPlan {
  /// From this row to the id of the person.
  path : Path
  /// The entity the person is a row of.
  to : String
  /// He may see it too, but it is not his: erasing him leaves it.
  shared : Bool
  /// Reached along a reference that is said to be written once.
  once : Bool
}

///|
#derive(Eq, Debug)
pub(all) struct ColumnPlan {
  name : String
  ty : TypePlan
  how : How
  owners : Array[OwnerPlan]
  /// The place in the entity and the group of columns it came with, when it came with one.
  group : (String, String)?
}

///|
#derive(Eq, Debug)
pub(all) struct EntityPlan {
  name : String
  columns : Array[ColumnPlan]
  /// Nobody makes a row of it or takes one away. This counts the rows of another entity that have the same in some
  /// columns: there is one as long as there are any of them, and what they have is its key.
  projects : DerivedPlan?
}

///|
/// The entity of whose rows this one is made, where nobody writes it.
pub fn EntityPlan::made_of(self : EntityPlan) -> String? {
  self.projects.map(d => d.source)
}

///|
pub fn EntityPlan::column(self : EntityPlan, name : String) -> ColumnPlan? {
  self.columns.iter().find_first(c => c.name == name)
}

///|
/// What a module holds.
#derive(Debug)
pub(all) enum PartPlan {
  Entity(EntityPlan, LimitsPlan)
  Interaction(AskPlan)
  Process(ProcessPlan)
  Timer(TimerPlan)
  Setting(SettingPlan)
  Unfinished(UnfinishedPlan)
  Query(QueryPlan)
  Wait(WaitPlan)
  Contact(ContactPlan)
}

///|
pub(all) struct ModulePlan {
  name : String
  parts : Array[PartPlan]
  wires : Array[WirePlan]
  derived : Array[DerivedPlan]
  /// Of the rules of its parts and of its wires, those of which something is said besides.
  said : Array[SaidPlan]
  /// The entities of which it is not put on record what becomes of their rows, and why, where that is
  /// said.
  unrecorded : Array[(String, String?)]
  /// Every entity as an author had it in hand where he used it, with what he used it for: each has to
  /// be the one that is declared.
  used : Array[(String, EntityPlan)]
  /// What could not be told in a plan because it is wrong already. Read it with `mistakes`: the records in
  /// it have theirs.
  unfit : Array[Mistake]
}

///|
/// What it says of a row may be something else later. Of what stays as it was given, only what is
/// personal: erasing clears it.
pub fn ColumnPlan::varies(self : ColumnPlan) -> Bool {
  !(self.how is (Fixed | Link | Caller(_) | Sequence)) || self.ty.personal()
}
