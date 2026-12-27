///|
/// The moment would come, and nobody would notice that nothing is done.
let nothing_when_due : Rule = {
  id: "C1.nothing_when_due",
  code: "C1",
  run: w => {
    let out = []
    for t in w.program.timers {
      if t.steps is [] {
        out.push(
          (
            t.name,
            "no module says what is done when it is due: say it in the wires of one, with on(timer.due(), ..), or leave the timer out",
          ),
        )
      }
    }
    out
  },
}
