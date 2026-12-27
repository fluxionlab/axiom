// What a decision hands over it has let in itself. What a rule makes of it is what a rule has done, and so is what one
// makes of a row the decision has gone by.

///|
let ninth : @plan.EffectPlan = Set(put("k", number(9L)))

///|
/// Those with nine in `k`, which the decision says nothing of.
let of_nines : @plan.Ast = same(of_line("k"), number(9L))

///|
fn to_the_first(
  name : String,
  effects : Array[@plan.EffectPlan],
) -> @plan.StepPlan {
  step(name, "Thing", things(same(of_thing("n"), number(5L))), effects)
}

///|
/// A row the decision hands over is there before any rule. What a rule makes of it, be it the one of its birth,
/// is not the decision's.
async test "a new row: what a rule writes of it is not the decision's" {
  let nine = same(of_line("m"), number(9L))
  let both : @plan.Ast = Apply(And, [nine, of_nines])
  let on_birth = (effects : Array[@plan.EffectPlan]) => {
    [on_new([step("a", "Thing", At(OwnRow), effects)])]
  }
  let (reads, codes) = by_things(Some(both), gives=[(1L, 9L)])
  it_ends(
    boxes([], reads~, wires=on_birth([ninth])),
    codes,
    "and then a has added",
  )
  it_ends(
    boxes([], reads~, wires=on_birth([ninth]), checks=[at_most("things", 9L)]),
    codes,
    "done",
  )
  let (reads, codes) = by_things(Some(nine), gives=[(1L, 9L)])
  it_ends(boxes([], reads~, wires=on_birth([ninth])), codes, "done")
}

///|
/// A decision goes by what each thing of the box holds, and then one of them grows. That is right where something
/// goes through them once more, and refuses; through all of them, and not through that one alone.
async test "one of them is another: a rule that goes through some of them has not gone through all" {
  let (reads, codes) = by_things(None)
  let grows = to_the_first("a", [Set(put("m", plus(of_thing("m"), number(1L))))])
  let goes = async fn(which : @plan.Ast, so : String) {
    let looks = {
      ..step("b", "Thing", things(which, of=IdOf(Event)), []),
      arms: [
        {
          if_: When(Apply(AtMost, [number(99L), of_thing("m")])),
          then: Refuse(refusal("too_much")),
        },
        { if_: Otherwise, then: Skip(Some("it is fine")), },
      ],
    }
    let moves = step("m", "Box", named, [
      Moves(column="state", from=["Open"], to="Full", or_refuse=None),
    ])
    it_ends(boxes([grows, moves], reads~, wires=[on_full([looks])]), codes, so)
  }
  goes(yes, "done")
  goes(same(of_thing("n"), number(5L)), "a has changed that")
  goes(same(of_thing("n"), number(6L)), "a has changed that")
}
