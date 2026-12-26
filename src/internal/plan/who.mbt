///|
#derive(Eq, Debug)
pub(all) struct RefusalPlan {
  code : String
  status : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum WhoKind {
  /// Whoever it is, signed in or not.
  Anyone
  /// Somebody with a row of his own.
  Account
  /// The application itself: when something falls due, for upkeep.
  System
  /// Another system that reports what has happened there.
  Outside
}

///|
/// What has to hold of the caller, and the answer when it does not.
#derive(Eq, Debug)
pub(all) struct TermPlan {
  cond : Ast
  or_refuse : RefusalPlan
}

///|
/// A smaller group within a kind of caller.
#derive(Eq, Debug)
pub(all) struct OnlyPlan {
  name : String
  term : TermPlan
}

///|
/// Where one who no longer counts is let through all the same.
#derive(Eq, Debug)
pub(all) struct WaiverPlan {
  codes : Array[String]
  why : String
}

///|
/// The caller acts through a row of his own: which column of it points at the layer below.
#derive(Eq, Debug)
pub(all) struct LayerPlan {
  through : Path
  as_ : WhoPlan
}

///|
/// A kind of caller as it is used in one place: how it is declared, and what that place adds, which
/// is `only` and `waiver`.
#derive(Eq, Debug)
pub(all) struct WhoPlan {
  kind : WhoKind
  name : String
  /// The entity he has a row of; only an account has one.
  of : EntityPlan?
  /// When he still counts, the first that does not hold giving the answer.
  live : Array[TermPlan]
  /// Why he never stops counting, when that is said.
  never_stops : String?
  layer : LayerPlan?
  only : Array[OnlyPlan]
  waiver : WaiverPlan?
}

///|
/// This layer and those below it, from the top.
pub fn WhoPlan::layers(self : WhoPlan) -> Array[WhoPlan] {
  match self.layer {
    Some(l) => [self, ..l.as_.layers()]
    None => [self]
  }
}

///|
/// All that has to be known to tell whether he may: his layers, those `is_live` asks about, and
/// theirs.
pub fn WhoPlan::needed(self : WhoPlan) -> Array[WhoPlan] {
  let out = []
  for w in self.layers() {
    out.push(w)
    for t in w.terms() {
      t.cond.walk(x => if x is IsLive(other, _) { out.append(other.needed()) })
    }
  }
  out
}

///|
/// All that is ever asked of him here, of this layer alone, whatever is let through: for who looks for what
/// is written there, or takes locks, where one too many does no harm.
pub fn WhoPlan::terms(self : WhoPlan) -> Array[TermPlan] {
  [..self.live, ..self.only.map(o => o.term)]
}

///|
/// What is asked of him here when he comes himself, of this layer alone: what is let through is left out.
pub fn WhoPlan::asked(self : WhoPlan) -> Array[TermPlan] {
  let waived = self.waiver.map_or([], w => w.codes)
  [
    ..self.live.filter(t => !waived.contains(t.or_refuse.code)),
    ..self.only.map(o => o.term),
  ]
}

///|
/// What has to hold for him to count when somebody else is asked about him: each layer from the top, and
/// what is asked of it. Whoever tells whether somebody counts, a rule, a read or a check, goes by this and
/// by nothing of his own.
///
/// What a layer below is declared to let through does not count against him, as it does not when he comes
/// himself. On the top layer that is said of the one place he comes to, and says nothing of whether he
/// still counts.
pub fn WhoPlan::counted_by_layer(
  self : WhoPlan,
) -> Array[(WhoPlan, Array[TermPlan])] {
  self
  .layers()
  .mapi((i, layer) => {
    (layer, if i == 0 { layer.terms() } else { layer.asked() })
  })
}

///|
/// The same, all layers together.
pub fn WhoPlan::counted_by(self : WhoPlan) -> Array[TermPlan] {
  self.counted_by_layer().map(l => l.1).flatten()
}

///|
/// Both are uses of one declaration. What a place adds is left aside, except on the layer below:
/// there it is part of the declaration.
pub fn WhoPlan::same_kind(self : WhoPlan, other : WhoPlan) -> Bool {
  self.kind == other.kind &&
  self.name == other.name &&
  self.of.map(e => e.name) == other.of.map(e => e.name) &&
  self.live == other.live &&
  self.never_stops == other.never_stops &&
  (match (self.layer, other.layer) {
    (None, None) => true
    (Some(a), Some(b)) =>
      a.through == b.through &&
      a.as_.same_kind(b.as_) &&
      a.as_.only == b.as_.only &&
      a.as_.waiver == b.as_.waiver
    _ => false
  })
}

///|
/// The codes of `live`, each once.
pub fn WhoPlan::codes(self : WhoPlan) -> Array[String] {
  let out = []
  for t in self.live {
    if !out.contains(t.or_refuse.code) {
      out.push(t.or_refuse.code)
    }
  }
  out
}

///|
/// `live` asks this column of his own row.
pub fn WhoPlan::asks_own(self : WhoPlan, column : String) -> Bool {
  let mut hit = false
  for t in self.live {
    t.cond.walk(x => {
      if x is Mine({ hops: [], column: c, .. }) && c == column {
        hit = true
      }
    })
  }
  hit
}

///|
/// Whether he counts while his state columns are in these states; `None` where that goes by
/// something else too.
pub fn WhoPlan::counts(self : WhoPlan, at : Array[(String, String)]) -> Bool? {
  let mut sure = true
  for t in self.live {
    let held = t.cond.settled(x => {
      if x is Mine({ hops: [], column, .. }) {
        at.iter().find_first(s => s.0 == column).map(s => Choice(s.1))
      } else {
        None
      }
    })
    match held {
      Some(Bool(false)) => return Some(false)
      Some(Bool(true)) => ()
      _ => sure = false
    }
  }
  if sure {
    Some(true)
  } else {
    None
  }
}

///|
/// The columns of a row that change after its birth.
///
/// How a derived column is computed is not said yet. A count is no sign that somebody no longer
/// counts and a moment may be one, so until it is said every one of them is taken as a sign.
pub fn EntityPlan::changing(self : EntityPlan) -> Array[ColumnPlan] {
  self.columns.filter(c => c.how is (Mutable | Kept(_) | State(_) | Derived))
}

///|
/// One layer of who is calling.
#derive(Eq, Debug)
pub(all) struct StandingPlan {
  /// It was hung as it is declared: an account that signed in, or a layer on top of an account.
  hung : Bool
  name : String
  of : String
  id : String
  /// Which column of the row points at the layer below, and the name of that layer.
  through : (String, String)?
  /// The answer where the row is not there or points at somebody else.
  gone : RefusalPlan
}

///|
/// Who is calling, this time.
#derive(Eq, Debug)
pub(all) struct ByPlan {
  kind : WhoKind
  name : String
  /// Of a task of the application its name; empty where nobody is known.
  id : String
  claims : Array[(String, TypePlan, Value)]
  /// The one who signed in first, then what he acts as.
  layers : Array[StandingPlan]
  /// It is good before this moment, in milliseconds.
  until : Int64?
}
