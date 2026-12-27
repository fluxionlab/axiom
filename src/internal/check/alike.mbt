///|
/// Rows are told to belong to the one that has the same in some columns. There is no telling which, where several
/// may; and whoever looked at a row that was found by what is personal or secret would know that.
let alike : Array[Rule] = [
  {
    id: "C8.alike_no_key",
    code: "C8",
    run: w => {
      groups(w, (d, pairs) => {
        guard w.program.key_of_group(d) is None else { None }
        Some(
          "is computed from each \{d.source} that has the same \{listed(pairs.map(p => p.1))}, and that is no key of a \{d.entity} in every state, so there may be several: write a key([..]) of just these columns, without while_",
        )
      })
    },
  },
  {
    id: "C8.alike_hidden",
    code: "C8",
    run: w => {
      groups(w, (d, pairs) => {
        guard w.by_name.get(d.source) is Some(source) &&
          pairs
          .iter()
          .find_first(p => {
            source.column(p.0) is Some(c) && (c.ty.personal() || c.ty.secret())
          })
          is Some((column, _)) else {
          None
        }
        Some(
          "is computed from each \{d.source} that has the same \{column}, which is personal or secret: what is counted would tell it. Group them by a column that is neither, or by a reference",
        )
      })
    },
  },
]

///|
/// What is wrong with a column that is computed from rows with something the same.
fn groups(
  w : World,
  told : (@plan.DerivedPlan, Array[(String, String)]) -> String?,
) -> Array[(String, String)] {
  let out = []
  for d in w.program.derived {
    if d.by is Alike(pairs) && told(d, pairs) is Some(what) {
      out.push(("\{d.entity}.\{d.column}", what))
    }
  }
  out
}
