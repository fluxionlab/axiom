///|
/// What is computed out of what is somebody's, and is said to be of another. Whoever writes something of his
/// holds him, and a rule holds whom it writes something of: here that is whoever the rows it is computed from
/// are of. Where in nothing that writes one of those rows anybody is held who could be the other, each of them
/// comes to nothing. Where one is, he may be the same, and nobody can tell here.
let of_another : Rule = {
  id: "C18.of_another",
  code: "C18",
  run: w => {
    let out = []
    let mut roots : Array[@plan.RootPlan]? = None
    for d in w.program.derived {
      // What is looked up stands in no row, so nobody writes it.
      guard !(d.formula is Lookup(_)) &&
        d.formula.takes() is Some(value) &&
        w.by_name.get(d.entity) is Some(e) &&
        e.column(d.column) is Some(column) else {
        continue
      }
      let whose = w.whose(d.source, value)
      let others = column.owners.filter(o => {
        !o.shared && whose is [_, ..] && !whose.iter().any(x => x.1 == o.to)
      })
      guard others is [_, ..] else { continue }
      let all = match roots {
        Some(all) => all
        None => {
          let all = @locks.roots(w.program)
          roots = Some(all)
          all
        }
      }
      let writing = all.filter(r => {
        r.nodes.iter().any(n => n.entity == d.source)
      })
      for o in others {
        guard writing is [_, ..] &&
          !writing
          .iter()
          .any(r => {
            r.rows.iter().any(l => l.entity == o.to) ||
            r.nodes.iter().any(n => n.entity == o.to)
          }) else {
          continue
        }
        let said = whose.map(x => "\{x.0}, a \{x.1}").join(" and ")
        out.push(
          (
            "\{d.entity}.\{d.column}",
            "is said to be of \{way_to(o.path)}, a \{o.to}, and is computed from what is of \{said}: whoever writes a \{d.source} holds the one and not the other, so nothing of it could be written. Say with held_by(..) that it is of whom the \{d.source} is of, or leave out what is personal with or_erased(..)",
          ),
        )
      }
    }
    out
  },
}

///|
/// Of whom the personal data in it is that is worked out from a row of this entity: the way to him, and what
/// he is a row of.
fn World::whose(
  self : World,
  source : String,
  value : @plan.Ast,
) -> Array[(String, String)] {
  let out = []
  value.walk(x => {
    guard x is Cell(Line, path) else { return }
    let mut at = source
    for hop in path.hops {
      at = hop.to
    }
    guard self.by_name.get(at) is Some(e) &&
      e.column(path.column) is Some(column) else {
      return
    }
    for o in column.owners {
      let one = (way_to({ ..o.path, from: at, }), o.to)
      if !o.shared && !out.contains(one) {
        out.push(one)
      }
    }
  })
  out
}

///|
fn way_to(path : @plan.Path) -> String {
  "\{path.from}.\{[..path.hops.map(h => h.via), path.column].join(".")}"
}
