///|
/// An item of a payload or of a record.
#derive(Eq, Debug)
pub(all) struct ItemPlan {
  name : String
  ty : TypePlan
  /// Whose the row is that it names; only an item that is an id, or a list of them, has it.
  whose : WhosePlan?
  /// The same id may stand in the list twice.
  repeats : Bool
  /// The answer where the row it names is not there, when the author gave one.
  missing : RefusalPlan?
  /// It comes with the version the caller has seen.
  seen : Bool
  /// Kept with the event only: no rule and no decision uses it.
  only_noted : Bool
  /// Whose personal data it is, where he is found by a key of his.
  holder : HolderPlan?
  /// The same, where what was given says who he is.
  owners : Array[OwnerPlan]
}

///|
/// The one who has a key with what was given, told when it is written down.
#derive(Eq, Debug)
pub(all) struct HolderPlan {
  /// The entity he is a row of.
  to : String
  /// The place of the key in `LimitsPlan::keys`, -1 where there is none.
  key : Int32
  /// Each column of the key, and the item that has to be the same.
  by : Array[(String, String)]
}

///|
/// Several items told as one, and who may give them: `mine` inside speaks of a caller of this kind.
#derive(Eq)
pub(all) struct RecordPlan {
  who : WhoPlan
  items : Array[ItemPlan]
  /// What has to hold among them.
  checks : Array[CheckPlan]
  /// As `ModulePlan::unfit`: a record is had by its type alone, and no module holds it.
  unfit : Array[Mistake]
}

///|
/// Whose the row is that an item names, as the author chose.
#derive(Eq, Debug)
pub(all) struct WhosePlan {
  /// The entity the row is of.
  to : String
  by : PickPlan
  /// What has to hold besides, whichever way he is tied to it, in the order it was written.
  also : Array[AlsoPlan]
  /// Why it has nothing to do with the other rows the payload names, when that is said.
  on_its_own : String?
}

///|
#derive(Eq, Debug)
pub(all) enum PickPlan {
  Anyones
  /// One of these ways has to tie him to it, the first that does being the one told; each has a name.
  His(Array[(String, Ast)])
  /// The column that has to be the same as this item of the payload.
  Code(Path, String, TypePlan)
}

///|
#derive(Eq, Debug)
pub(all) enum AlsoPlan {
  /// It must not be his own: what would make it so.
  Never(Ast)
  /// It fits the row another item names: that item, and that there is such a row, a `Beside`.
  Fits(String, Ast)
}

///|
/// The row has to be looked at to tell whether it will do. Where it does not, or is not there, the
/// answer is `not_found`, whichever of the two it is.
pub fn WhosePlan::looks(self : WhosePlan) -> Bool {
  !(self.by is Anyones) || self.also is [_, ..]
}

///|
/// Its own rows are asked for, so somebody with a row of his own has to ask.
pub fn WhosePlan::asks_his(self : WhosePlan) -> Bool {
  self.by is His(_) || self.also.iter().any(a => a is Never(_))
}

///|
/// All that has to hold of the row, `Line`, for each way.
pub fn WhosePlan::ways(self : WhosePlan) -> Array[(String, Ast)] {
  let ways : Array[(String, Ast?)] = match self.by {
    Anyones => if self.also is [] { [] } else { [("anyones", None)] }
    His(ways) => ways.map(w => (w.0, Some(w.1)))
    Code(column, item, ty) =>
      [("code", Some(Apply(Equal, [Cell(Line, column), Arg(item, ty)])))]
  }
  ways.map(w => {
    let mut all = w.1
    for a in self.also {
      let one : Ast = match a {
        Never(his) => Apply(Not, [his])
        Fits(_, there) => there
      }
      all = match all {
        Some(x) => Some(Apply(And, [x, one]))
        None => Some(one)
      }
    }
    (w.0, all.unwrap_or(Lit(Bool(true))))
  })
}

///|
/// A row named by a payload, where it stands in it.
#derive(Debug)
pub(all) struct NamedPlan {
  /// `lines.slot_id`: the records on the way, then the item.
  at : String
  /// The same, name by name: a name can have a dot in it.
  names : Array[String]
  item : ItemPlan
  whose : WhosePlan
  /// Whom `me` speaks of in it.
  who : WhoPlan
  /// The items `fits` and `by_code` can name: those it stands next to.
  beside : Array[ItemPlan]
  /// There may be several: it is in a list, or a record around it is.
  many : Bool
}

///|
/// An item of the payload, where it stands in it. A record in it is an item too, and so is
/// everything in the record.
#derive(Debug)
pub(all) struct PlacedPlan {
  at : String
  names : Array[String]
  item : ItemPlan
  who : WhoPlan
  beside : Array[ItemPlan]
  many : Bool
}

///|
/// Every item of the payload, those in records included. Whoever looks at a payload item by item
/// goes through this, so that a row named in a record is not passed over.
pub fn AskPlan::placed(self : AskPlan) -> Array[PlacedPlan] {
  let out = []
  fn go(
    items : Array[ItemPlan],
    who : WhoPlan,
    before : Array[String],
    many : Bool,
  ) -> Unit {
    for item in items {
      let names = [..before, item.name]
      let at = names.join(".")
      let (inside, list) = match item.ty.bare() {
        List(t) => (t.record(), true)
        t => (t.record(), false)
      }
      let many = many || list
      out.push({ at, names, item, who, beside: items, many, })
      if inside is Some(record) {
        go(record.items, record.who, names, many)
      }
    }
  }

  go(self.items, self.who, [], false)
  out
}

///|
/// Every row the payload names.
pub fn AskPlan::named(self : AskPlan) -> Array[NamedPlan] {
  self
  .placed()
  .filter_map(p => {
    p.item.whose.map(whose => {
      at: p.at,
      names: p.names,
      item: p.item,
      whose,
      who: p.who,
      beside: p.beside,
      many: p.many,
    })
  })
}

///|
/// All that has to be known to tell whether he may, as `WhoPlan::needed` says it, those that whose a
/// row is asks about included.
pub fn AskPlan::needed(self : AskPlan) -> Array[WhoPlan] {
  let out = self.who.needed()
  for p in self.placed() {
    if p.item.ty.innermost() is Record(r) && r.who.kind is Account {
      out.append(r.who.needed())
    }
    if p.item.whose is Some(whose) {
      for way in whose.ways() {
        way.1.walk(x => if x is IsLive(other, _) { out.append(other.needed()) })
      }
    }
  }
  out
}
