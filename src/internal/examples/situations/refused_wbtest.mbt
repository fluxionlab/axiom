// Several rules refuse at once, or one rule refuses for several rows: which of the refusals is told. What
// is said to be first is told first. Of those of which nothing is said it is the one that is written
// first, whatever the ids of the rows are.

///|
struct Porch {
  x : @m.Field[Porch, Int64, @m.Mutable]
}

///|
let porch_pen : @m.Pen[Porch] = @m.pen(@m.name("Porch"), c => {
  x: c.mutable("x", @m.int),
})

///|
let porch : @m.Entity[Porch] = porch_pen.entity()

///|
struct Swing {
  porch : @m.Field[Swing, @m.Id[Porch], @m.Link]
  n : @m.Field[Swing, Int64, @m.Mutable]
  st : @m.Field[Swing, St, @m.Staged]
}

///|
let swing_pen : @m.Pen[Swing] = @m.pen(@m.name("Swing"), c => {
  porch: c.refers("porch_id", porch.name),
  n: c.mutable("n", @m.int),
  st: c.state("st", all=all_st, born=[P, H]),
})

///|
let swing : @m.Entity[Swing] = swing_pen.entity()

///|
struct Repaint {
  porch : @m.Field[Repaint, @m.Id[Porch], @m.Told]
}

///|
let repaint : @m.Interaction[Repaint, Unit, @m.System] = @m.interaction(
  "Repaint",
  who=@m.system,
  outcome=@m.done(),
  i => { porch: i.arg_id("porch_id", porch.name, @m.anyones()), },
)

///|
let zulu : @m.Refusal = @m.refusal("zulu", status=409)

///|
let alpha : @m.Refusal = @m.refusal("alpha", status=409)

///|
/// For the swings of the porch that are in this state it refuses with this code.
fn says_no(
  i : Repaint,
  st : St,
  code : @m.Refusal,
  place? : Int32,
) -> @m.Step[Repaint] {
  let step = @m.each(
    swing,
    within=swing.f.porch,
    of=e => e[i.porch],
    where_=(x, _) => x[swing.f.st].among([st]),
    order_by=[],
    any_order="each refuses",
    rows=@m.OnlyOld,
    (_, _) => @m.always(@m.refuse(code)),
  )
  at_place(step, place, swing)
}

///|
/// The codes that are told on a porch with two swings, one free and one held. It is done over and over, for
/// the ids of the rows are others each time.
async fn codes(
  name : String,
  expect : String,
  steps : (Repaint) -> Array[@m.Step[Repaint]],
) -> Unit {
  let m = @m.module_("swings", [porch.part(), swing.part(), repaint.part()], wires=w => {
    w.when_asked(repaint, (i, _) => steps(i))
  })
  on_both(name, expect, async fn(store) {
    let trial = @trial.Trial::open([m], store~, starts_at=start)
    let out = []
    for _ in 0..<12 {
      let id = trial.seed(porch, [@trial.holds(porch.f.x, 0L)])
      for st in [P, H] {
        ignore(
          trial.seed(swing, [
            @trial.holds(swing.f.porch, id),
            @trial.holds(swing.f.n, 0L),
            @trial.holds(swing.f.st, st),
          ]),
        )
      }
      let code = try {
        ignore(
          trial
          .app()
          .dispatch(repaint, by=trial.door().system("c"), [
            repaint.f.porch.to(id),
          ]),
        )
        "done"
      } catch {
        @m.Refused(code~, ..) => code
        error => "\{error}"
      }
      if !out.contains(code) {
        out.push(code)
      }
    }
    trial.close()
    out.join(", ")
  })
}

///|
async test "of two rules that refuse and of which nothing is said, the one that is written first is told" {
  codes("zulu is written first", "zulu", i => {
    [says_no(i, P, zulu), says_no(i, H, alpha)]
  })
  codes("alpha is written first", "alpha", i => {
    [says_no(i, H, alpha), says_no(i, P, zulu)]
  })
}

///|
async test "the one that is said to be first is told, wherever it is written" {
  codes("zulu is first", "zulu", i => {
    [says_no(i, H, alpha, place=2), says_no(i, P, zulu, place=1)]
  })
}

///|
async test "one rule refuses for two rows in no order: the arm that is written first is told" {
  let both = (i : Repaint, turned : Bool) => {
    @m.each(
      swing,
      within=swing.f.porch,
      of=e => e[i.porch],
      where_=(_, _) => @m.lit(true),
      order_by=[],
      any_order="each refuses",
      rows=@m.OnlyOld,
      (x, _) => {
        if turned {
          @m.when(x[swing.f.st].among([H]), @m.refuse(alpha)).otherwise(
            @m.refuse(zulu),
          )
        } else {
          @m.when(x[swing.f.st].among([P]), @m.refuse(zulu)).otherwise(
            @m.refuse(alpha),
          )
        }
      },
    )
  }
  codes("zulu is the first arm", "zulu", i => [both(i, false)])
  codes("alpha is the first arm", "alpha", i => [both(i, true)])
}

///|
/// It refuses where no swing of the porch is in this state.
fn wants_one(
  i : Repaint,
  st : St,
  code : @m.Refusal,
  place? : Int32,
) -> @m.Step[Repaint] {
  let step = @m.each(
    swing,
    within=swing.f.porch,
    of=e => e[i.porch],
    where_=(x, _) => x[swing.f.st].among([st]),
    order_by=[],
    any_order="nothing is done to them",
    rows=@m.OnlyOld,
    if_none=Some(code),
    (_, _) => @m.always(@m.skip(why="there is one")),
  )
  at_place(step, place, swing)
}

///|
/// That there is none is told when the set has been looked for, before any row has gone through an arm. It has
/// no more say for that than what an arm refuses: what is written first is told.
async test "that a set is empty is told in the turn of its rule, and not before what others refuse" {
  codes("an arm, and then an empty set", "zulu", i => {
    [says_no(i, P, zulu), wants_one(i, D, alpha)]
  })
  codes("an empty set, and then an arm", "alpha", i => {
    [wants_one(i, D, alpha), says_no(i, P, zulu)]
  })
  codes("two empty sets", "zulu", i => {
    [wants_one(i, D, zulu), wants_one(i, D, alpha)]
  })
  codes("the arm is said to be first", "zulu", i => {
    [wants_one(i, D, alpha, place=2), says_no(i, P, zulu, place=1)]
  })
  codes("the empty set is said to be first", "alpha", i => {
    [says_no(i, P, zulu, place=2), wants_one(i, D, alpha, place=1)]
  })
  codes("the set has a row, and so only the arm refuses", "zulu", i => {
    [wants_one(i, H, alpha), says_no(i, P, zulu)]
  })
}
