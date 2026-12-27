// What says without a pen what a pen says now. It is here only until nothing uses it any more: the examples are moved
// one by one, and this file goes away with the last of them.

///|
/// As `Pen::process`, with rules about any row, which are to be caused by the state the one that sent the
/// request comes into.
pub fn[E, S : State, P] process(
  name : String,
  of~ : Entity[E],
  state~ : (E) -> Field[E, S, Staged],
  starts~ : Array[S],
  sends~ : (Host[E, Plain]) -> Array[Sent[E]],
  retry~ : Retry,
  receipt~ : (Columns[P]) -> P,
  completed~ : (P) -> Array[Step[Answer[E, P]]],
  failed~ : Array[Step[Answer[E, Failure]]],
  unknown~ : S,
  look_up~ : LookUp,
  turned~ : Turned[E, P],
  late? : Late[E, P],
) -> Process[E, P] {
  asked_outside(
    name,
    of,
    { ..Bag::empty(), used: [of.plan], },
    state(of.f).name,
    starts.map(s => Choice::text(s)),
    sends({ unit: (), }),
    retry,
    receipt,
    completed=(f, into) => into.steps("\{name} completed", completed(f)),
    failed=into => into.steps("\{name} failed", failed),
    unknown=Choice::text(unknown),
    look_up,
    turned,
    late,
  )
}

///|
/// As `turned_does`, with rules about any row.
pub fn[E, P] turned_rules(
  completed~ : (P) -> Array[Step[Answer[E, P]]],
  failed~ : Array[Step[Answer[E, Failure]]],
) -> Turned[E, P] {
  {
    make: (name, _, p, into) => {
      Rules(
        completed=into.steps("\{name} turned completed", completed(p)),
        failed=into.steps("\{name} turned failed", failed),
      )
    },
  }
}

///|
/// As `late_does`, with rules about any row.
pub fn[E, P] late_rules(
  completed~ : (P) -> Array[Step[Answer[E, P]]],
  failed~ : Array[Step[Answer[E, Failure]]],
) -> Late[E, P] {
  {
    make: (name, _, p, into) => {
      Rules(
        completed=into.steps("\{name} late completed", completed(p)),
        failed=into.steps("\{name} late failed", failed),
      )
    },
  }
}
