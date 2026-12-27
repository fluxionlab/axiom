///|
/// Whether a row was made in this very dispatch is known while it is done, of the rows it is about. A
/// request that is sent has none, and of a row that is walked to it is not kept.
let newborn : Rule = {
  id: "C62.newborn",
  code: "C62",
  run: w => {
    let out : Array[(String, String)] = []
    let hidden = w.program.hidden()
    for p in w.program.processes {
      for sent in p.sends {
        if sent.value.asks_newborn() && hidden.read_anew(sent) {
          out.push(
            (
              "\{p.name}.\{sent.name}",
              "asks whether a row was made in this dispatch (newborn), and it is read each time the request is sent, when there is none: ask it with a value that is kept with the request, or leave it out",
            ),
          )
        }
      }
    }
    for p in w.places {
      let why = if p.ast.asks_newborn_afar(false) {
        "asks whether a row that a reference leads to was made in this dispatch (newborn), and that is only known of the row the rule is about: ask it in a rule about that row"
      } else if p.host is Given(_) && p.ast.asks_newborn() {
        "asks whether what is given was made in this dispatch (newborn), and it is no row: ask it in a rule about the row that is meant"
      } else {
        continue
      }
      if !out.contains((p.at, why)) {
        out.push((p.at, why))
      }
    }
    out
  },
}

///|
fn @plan.Ast::asks_newborn(self : @plan.Ast) -> Bool {
  let mut asked = false
  self.walk(x => if x is Newborn(_) { asked = true })
  asked
}

///|
/// Whether it asks that of a row that is walked to.
fn @plan.Ast::asks_newborn_afar(self : @plan.Ast, afar : Bool) -> Bool {
  match self {
    Newborn(_) => afar
    Held(h) => h.body.asks_newborn_afar(afar || h.at is [_, ..])
    _ => self.parts().iter().any(x => x.asks_newborn_afar(afar))
  }
}
