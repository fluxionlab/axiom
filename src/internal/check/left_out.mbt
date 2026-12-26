///|
/// Whoever makes a row says what is in it. A column that he leaves out is told when the application is
/// opened, and not by the first who has such a row made; so it is of one that may be empty, for whether it
/// was forgotten or is to be empty nobody else can tell.
let left_out : Rule = {
  id: "C20.left_out",
  code: "C20",
  run: each_rule((w, c) => {
    let out = []
    for branch in c.step.branches() {
      guard branch.1 is Apply(effects) else { continue }
      for effect in effects {
        guard effect is Born(entity~, cells) && w.by_name.get(entity) is Some(e) else {
          continue
        }
        let numbered = w.program
          .limits_of(entity)
          .map_or([], l => l.sequences.map(s => s.0))
        for column in e.columns {
          let is_said_by_him = match column.how {
            Fixed | Link | Mutable | State(_) => !numbered.contains(column.name)
            // The framework writes these, or it is said with the column what it begins with.
            Kept(_) | Caller(_) | Derived | Sequence | Tail(_, _) => false
          }
          if is_said_by_him && !cells.iter().any(x => x.column == column.name) {
            let empty = if column.ty.nullable() {
              ", and where it is to be empty write none()"
            } else {
              ""
            }
            out.push(
              "makes a \{entity} and does not say what its \{column.name} is: say it there\{empty}",
            )
          }
        }
      }
    }
    out
  }),
}
