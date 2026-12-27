// What is said of one row may go by the rows above it. Where one of those is written the row itself is not touched, and
// has to be found from there.

///|
/// A column of a row above that something said of a row goes by.
pub struct Above {
  /// The references that lead there from the row, each as it is stored.
  hops : Array[@plan.Hop]
  /// The column, which is stored there: the next reference on the way, or what is asked.
  column : String
}

///|
/// The entity of the row above.
pub fn Above::entity(self : Above) -> String {
  self.hops.last().map_or("", hop => hop.to)
}

///|
/// All that what is said of a row of `entity` goes by in the rows above it, those on the way included, each once. What
/// is looked up in a row above is not there either: the way goes on to where it stands. Whether somebody counts goes
/// by all that tells that of him.
pub fn above(
  program : @plan.Program,
  entity : String,
  said : @plan.Ast,
) -> Array[Above] {
  let out : Array[Above] = []
  for one in said.goes_by(host=true) {
    // None of what is kept of a row is said of the rows of another table.
    guard one.beside is None else { continue }
    let { hops, column, .. } = one.path
    let (hops, last) = stored(program, entity, hops, Some(column))
    for i in 1..<=hops.length() {
      let column = if i < hops.length() {
        hops[i].via
      } else {
        last.unwrap_or(column)
      }
      let hops = hops[:i].to_owned()
      if column != "id" &&
        !out
        .iter()
        .any(a => {
          a.column == column &&
          a.hops.length() == i &&
          a.hops.zip(hops).iter().all(h => h.0.via == h.1.via)
        }) {
        out.push({ hops, column, })
      }
    }
  }
  out
}
