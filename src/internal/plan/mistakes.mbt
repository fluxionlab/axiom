///|
/// Something that was wrong already where it was declared, and that no plan can tell: it is written down
/// there and then, and whoever opens an application is told.
///
/// It has no `Debug`, and that is on purpose. Every plan derives `Debug`, so a plan that is given a new
/// place to keep one in does not compile. The two that keep some say it by hand, `ModulePlan` by having
/// none and `RecordPlan` by writing its own, and `ModulePlan::mistakes` reads both.
#derive(Eq)
pub(all) struct Mistake {
  kind : MistakeKind
  at : String
  what : String
}

///|
/// One for each place in `src/model` that writes a mistake down; `scripts/ci.sh` sees to it that no two
/// places share one. A test takes the kinds from this type and asks for an example of each, so one that is
/// added is heard, or is told by that test. It has no `Debug` for the same reason as `Mistake`.
#derive(Eq, Hash, @quickcheck.Arbitrary)
pub(all) enum MistakeKind {
  GivenElsewhere
  FoundByNoKey
  ReadByNoKey
  HeldByNoKey
  ValueNotOfItsType
  NothingPersonalInGroup
  NoAnswerWhereNone
  AnswerNeverGiven
  NotForAGroup
  OwnerInsideGroup
  ReferenceThatChanges
  RowNamedByGroup
  AnswerCheckedElsewhere
  TurnGivenTwice
  DueNowhere
}

///|
/// The code the documents tell it by, and a name of its own after the dot.
pub fn MistakeKind::id(self : MistakeKind) -> String {
  match self {
    GivenElsewhere => "C1.given_elsewhere"
    FoundByNoKey => "C2.found_by_no_key"
    ReadByNoKey => "C2.read_by_no_key"
    ValueNotOfItsType => "C3.value_not_of_its_type"
    HeldByNoKey => "C18.held_by_no_key"
    NothingPersonalInGroup => "C18.nothing_personal_in_group"
    NoAnswerWhereNone => "C30.no_answer_where_none"
    AnswerNeverGiven => "C30.answer_never_given"
    NotForAGroup => "C60.not_for_a_group"
    OwnerInsideGroup => "C60.owner_inside_group"
    ReferenceThatChanges => "C60.reference_that_changes"
    RowNamedByGroup => "C60.row_named_by_group"
    AnswerCheckedElsewhere => "C60.answer_checked_elsewhere"
    TurnGivenTwice => "C64.turn_given_twice"
    DueNowhere => "C1.due_nowhere"
  }
}

///|
pub fn MistakeKind::code(self : MistakeKind) -> String {
  self.id().split(".").next().unwrap().to_owned()
}

///|
/// Every mistake a module brings with it: those it keeps, and those of the records its columns, payloads,
/// answers, queries and settings are of, each told by where the record stands. What holds a type is taken
/// apart by the names of its fields, so that one that is added does not compile until it is said here
/// whether there is a type in it.
pub fn ModulePlan::mistakes(self : ModulePlan) -> Array[Mistake] {
  // Their types are those of columns, payloads and answers.
  let {
    name: _,
    parts,
    wires: _,
    derived: _,
    said: _,
    unrecorded: _,
    used: _,
    unfit,
  } = self
  let out = unfit.copy()
  for part in parts {
    match part {
      Entity(e, _) => {
        let { name, columns, } = e
        for c in columns {
          let { name: column, ty, how: _, owners: _, group: _, } = c
          ty.mistakes("\{name}.\{column}", out)
        }
      }
      Interaction(ask) => {
        let {
          name,
          who: _,
          items,
          checks: _,
          needs: _,
          once: _,
          outcome: _,
          appends: _,
          ones: _,
          reads: _,
          rewrites: _,
          refuses: _,
          digests: _,
          steps: _,
          decides: _,
        } = ask
        items.each(i => i.mistakes(name, out))
      }
      Process(p) => {
        let {
          name,
          entity: _,
          column: _,
          starts: _,
          sends,
          times: _,
          within: _,
          unknown: _,
          look_up: _,
          receipt,
          checks: _,
          completed: _,
          failed: _,
          turned: _,
          late: _,
        } = p
        for s in sends {
          let { name: sent, ty, value: _, anew: _, } = s
          ty.mistakes("\{name}.\{sent}", out)
        }
        receipt.each(i => i.mistakes(name, out))
      }
      Setting(s) => {
        let { name, ty, } = s
        ty.mistakes(name, out)
      }
      Query(q) => q.mistakes(out)
      Wait(w) => {
        let { name: _, query, until: _, } = w
        query.mistakes(out)
      }
      Timer(_) | Unfinished(_) | Contact(_) => ()
    }
  }
  out
}

///|
fn QueryPlan::mistakes(self : QueryPlan, out : Array[Mistake]) -> Unit {
  let {
    name,
    entity: _,
    under: _,
    args,
    shows,
    where_: _,
    order: _,
    at_most: _,
    on_record: _,
  } = self
  for a in args {
    let { name: arg, ty, visible_by: _, } = a
    ty.mistakes("\{name}.\{arg}", out)
  }
  for s in shows {
    let { name: show, what, } = s
    match what {
      Told(_, ty) => ty.mistakes("\{name}.\{show}", out)
      // The type is that of the column.
      Column(_, ..) | Id | Version(_) => ()
    }
  }
}

///|
fn ItemPlan::mistakes(
  self : ItemPlan,
  within : String,
  out : Array[Mistake],
) -> Unit {
  let {
    name,
    ty,
    whose: _,
    repeats: _,
    missing: _,
    seen: _,
    only_noted: _,
    holder: _,
    owners: _,
  } = self
  ty.mistakes("\{within}.\{name}", out)
}

///|
/// Those of every record in it, which is found at `at`. A record has no name, so where something is in
/// it is told from there on.
pub fn TypePlan::mistakes(
  self : TypePlan,
  at : String,
  out : Array[Mistake],
) -> Unit {
  match self {
    Record({ who: _, items, checks: _, unfit, }) => {
      for m in unfit {
        let place = match m.at.strip_prefix(RECORD) {
          Some(rest) if rest.is_empty() || rest.has_prefix(".") =>
            "\{at}\{rest}"
          _ => m.at
        }
        out.push({ ..m, at: place, })
      }
      items.each(i => i.mistakes(at, out))
    }
    List(t)
    | Opt(t)
    | Edit(t)
    | Secret(t)
    | Personal(t, _)
    | NotPersonal(t, _) => t.mistakes(at, out)
    Text(_, _)
    | Int
    | Bool
    | Time
    | Span
    | Decimal(_, _)
    | Json
    | Blob
    | Vector(_)
    | Date
    | Zone
    | OneOf(_)
    | Id(_)
    | Points(_, _) => ()
  }
}

///|
/// What a record is called while its items are declared.
pub const RECORD : String = "record"

///|
#derive(Debug)
priv struct Shown {
  who : WhoPlan
  items : Array[ItemPlan]
  checks : Array[CheckPlan]
}

///|
/// Without the mistakes: an application that has one is not opened, and what this is written for, to tell
/// two versions of an application apart, is asked of those that are.
pub impl Debug for RecordPlan with fn to_repr(self) {
  let { who, items, checks, unfit: _, } = self
  Repr(Shown::{ who, items, checks, })
}
