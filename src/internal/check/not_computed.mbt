///|
/// The first who reads such a row would be stopped: it comes without the column.
let not_computed : Rule = {
  id: "C8.not_computed",
  code: "C8",
  run: w => {
    let out = []
    for e in w.program.entities {
      for c in e.columns {
        if c.how is Derived &&
          !w.program.derived
          .iter()
          .any(d => d.entity == e.name && d.column == c.name) {
          out.push(
            (
              "\{e.name}.\{c.name}",
              "is derived, and nothing computes it: say how in the wires of a module, with compute(..), or leave it out",
            ),
          )
        }
      }
    }
    out
  },
}
