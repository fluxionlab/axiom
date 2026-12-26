///|
/// What is said of rows that do not overlap. The compiler has seen to it that they begin and end with
/// something that is kept, that is nobody's secret and that is never erased.
let apart_rules : Array[Rule] = [
  {
    id: "C71.none_together",
    code: "C71",
    run: aparts((_, _, a) => {
      if a.columns is [] {
        [
          "it is not said which rows are not to overlap: name at least one column that they have the same",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C71.not_to_be_compared",
    code: "C71",
    run: aparts((w, e, a) => {
      a.columns.filter_map(name => {
        guard e.column(name) is Some(c) else { return None }
        if w.program.derived
          .iter()
          .any(d => {
            d.entity == e.name && d.column == name && d.formula is Lookup(_)
          }) {
          Some(
            "\{name} is read from another row and not kept in this one, so the database cannot tell by it which rows belong together",
          )
        } else if c.ty.secret() {
          Some(
            "\{name} is secret: whoever is refused would know that somebody else has the same",
          )
        } else if c.ty.bare() is (Json | Blob | Vector(_) | List(_) | Record(_)) {
          Some(
            "\{name} is not one value that is the same or not: name a column with an id, a text, a number or a choice",
          )
        } else {
          None
        }
      })
    }),
  },
  {
    id: "C71.two_kinds",
    code: "C71",
    run: aparts((_, e, a) => {
      if a.from == a.until {
        return ["it begins and ends with the same column, \{a.from}"]
      }
      match (e.column(a.from), e.column(a.until)) {
        (Some(x), Some(y)) if x.ty.bare() != y.ty.bare() =>
          [
            "it begins with \{a.from} and ends with \{a.until}, and these are not of one type",
          ]
        _ => []
      }
    }),
  },
  {
    id: "C71.no_state",
    code: "C71",
    run: aparts((_, _, a) => {
      if a.while_ is Some((column, [])) {
        ["while_= names no state of \{column}, so that no row would count"]
      } else {
        []
      }
    }),
  },
]

///|
fn aparts(
  told : (World, @plan.EntityPlan, @plan.ApartPlan) -> Array[String],
) -> (World) -> Array[(String, String)] {
  w => {
    let out = []
    for l in w.program.limits {
      guard w.by_name.get(l.entity) is Some(e) else { continue }
      for a in l.aparts {
        let at = "\{l.entity}, no two overlap from \{a.from} to \{a.until}"
        told(w, e, a).each(what => out.push((at, what)))
      }
    }
    out
  }
}
