///|
/// What can be told of the payloads and of whose the rows are that they name.
let named : Array[Rule] = [
  // ---- the items
  {
    id: "C37.empty_reason.points_to_parameter",
    code: "C37",
    run: taken(blank_in("points_to")),
  },
  {
    id: "C37.empty_reason.not_personal_parameter",
    code: "C37",
    run: taken(blank_in("not_personal")),
  },
  {
    id: "C41.parameter_personal_and_not",
    code: "C41",
    run: taken(ty => {
      if ty.said_both() {
        Some(
          "is said to be personal and also not personal: keep one of personal and not_personal",
        )
      } else {
        None
      }
    }),
  },
  {
    // An id only comes with `arg_id`, which asks whose it is; this is the one way left past it.
    id: "C30.whose_unsaid_points",
    code: "C30",
    run: w => {
      let out = []
      for x in w.items {
        let (act, p) = x
        if p.item.ty.innermost() is Points(_, _) {
          out.push(
            (
              "\{act}.\{p.at}",
              "names a row and does not say whose it may be, and \{p.who.name} asks: use arg_id. A payload does not take a mutable reference: take the id of the row",
            ),
          )
        }
      }
      out
    },
  },
  {
    id: "C30.record_for_others",
    code: "C30",
    run: w => {
      let out = []
      for i in w.interactions {
        for p in i.placed() {
          if p.item.ty.innermost() is Record(r) &&
            !(r.who.kind is Anyone) &&
            !r.who.same_kind(i.who) {
            out.push(
              (
                "\{i.name}.\{p.at}",
                "is a record for \{r.who.name}, and \{i.who.name} asks: declare it for who asks, or, where it does not ask whose a row is, for anyone",
              ),
            )
          }
        }
      }
      out
    },
  },
  // ---- whose the rows are
  {
    id: "C30.nobody_calling",
    code: "C30",
    run: rows((_, n) => {
      if nobody(n) {
        [
          (
            "",
            "asked by \{n.who.name}, who has nothing of his own: mine and never_mine cannot be used",
          ),
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C30.never_mine_unclear",
    code: "C30",
    run: rows((_, n) => {
      n.whose.also.filter_map(a => {
        if a is Never(his) && !his.ties(true, Line) {
          Some(
            (
              ", never_mine", "does not say which ones are his own: it needs an equality that leads to his id",
            ),
          )
        } else {
          None
        }
      })
    }),
  },
  {
    id: "C30.fits_no_id",
    code: "C30",
    run: rows((_, n) => {
      n.whose.also.filter_map(a => {
        if a is Fits(other, Beside(there)) && !fits_there(n, other, there) {
          Some(
            (
              ", fits",
              "the payload has no \{other} that points at a \{there.entity}",
            ),
          )
        } else {
          None
        }
      })
    }),
  },
  {
    id: "C30.fits_not_linked",
    code: "C30",
    run: rows((_, n) => {
      n.whose.also.filter_map(a => {
        if a is Fits(other, Beside(there)) &&
          fits_there(n, other, there) &&
          !there.linked(Line) {
          Some(
            (", fits", "never looks at \{other}: it has to tie this row to it"),
          )
        } else {
          None
        }
      })
    }),
  },
  {
    id: "C30.no_way",
    code: "C30",
    run: rows((_, n) => {
      if !nobody(n) && n.whose.by is His([]) {
        [("", "no way is given: nobody is tied to it")]
      } else {
        []
      }
    }),
  },
  {
    id: "C30.way_twice",
    code: "C30",
    run: rows((_, n) => {
      guard !nobody(n) && n.whose.by is His(ways) else { [] }
      again(ways.map(w => w.0), names=false).map(x => {
        (", \{told(x)}", "this way is given twice")
      })
    }),
  },
  {
    id: "C30.no_code_in_payload",
    code: "C30",
    run: rows((_, n) => {
      guard !nobody(n) && n.whose.by is Code(_, item, _) else { [] }
      if n.beside.iter().any(i => i.name == item && !i.ty.nullable()) {
        []
      } else {
        [(", code", "the payload has no code \{item}, or it may be left out")]
      }
    }),
  },
  {
    id: "C30.code_not_secret",
    code: "C30",
    run: rows((_, n) => {
      guard !nobody(n) && n.whose.by is Code(column, _, _) else { [] }
      if column.ty.secret() {
        []
      } else {
        [
          (
            ", code",
            "the column of by_code has to be secret, and \{column.text()} is not: with a phone number or a name as the code, anybody could try them one by one, and nothing would be on record",
          ),
        ]
      }
    }),
  },
  {
    id: "C30.way_not_his",
    code: "C30",
    run: ways((n, way) => {
      if n.whose.by is His(_) && !way.ties(true, Line) {
        [
          "never asks who is calling: it needs an equality between an id on this row, or on a row reached by has, and his own id",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C30.way_counts",
    code: "C30",
    run: ways((n, way) => {
      looked_for(n, way).filter_map(h => {
        if h.1 == 0 {
          Some(
            "how many rows there are cannot be locked: ask it in a rule or a decision. Here only whether there is one can be asked",
          )
        } else {
          None
        }
      })
    }),
  },
  {
    id: "C30.way_none_no_set",
    code: "C30",
    run: ways((n, way) => {
      looked_for(n, way).filter_map(h => {
        if h.1 < 0 && h.0.batch() is None {
          Some(
            "asks that there is no \{h.0.entity} and does not say within which set: it needs an equality that ties one of its references to this row, to a row on the way, or to him",
          )
        } else {
          None
        }
      })
    }),
  },
  {
    id: "C30.way_none_not_own",
    code: "C30",
    run: ways((n, way) => {
      looked_for(n, way).filter_map(h => {
        if h.1 < 0 && h.0.asks_who_counts() is Some(who) {
          Some(
            "asks that there is no \{h.0.entity}, and asks whether \{who} still counts. That may only go by the columns of \{h.0.entity} itself, for the anchor row does not guard who counts: write out what is meant of him by columns of \{h.0.entity}",
          )
        } else if h.1 < 0 && !h.0.own_only() {
          Some(
            "asks that there is no \{h.0.entity}, which may only go by the columns of \{h.0.entity} itself: the anchor row does not guard a row read one step further",
          )
        } else {
          None
        }
      })
    }),
  },
  {
    // Somebody with a row of his own is asked whose each of them is. Nobody else is, so that two rows
    // belong together has to be said.
    id: "C30.rows_not_related",
    code: "C30",
    run: w => {
      let out = []
      for i in w.interactions {
        if i.who.kind is Account {
          continue
        }
        let silent : Array[@plan.NamedPlan] = []
        for n in i.named() {
          if n.whose.on_its_own is None &&
            !n.whose.also.iter().any(a => a is Fits(_, _)) {
            silent.push(n)
            if n.many {
              silent.push(n)
            }
          }
        }
        for j, n in silent {
          let hit = silent[:j]
            .iter()
            .filter_map(m => {
              w.related(m.whose.to, n.whose.to).map(how => (m.at, how))
            })
            .head()
          if hit is Some((other, how)) {
            let names = if other == n.at { other } else { "\{other}, \{n.at}" }
            out.push(
              (
                "\{i.name}.\{n.at}",
                "names several rows (\{names}), \{how}, and nobody says whether they do: write fits(..), or on_its_own(why=..)",
              ),
            )
            break
          }
        }
      }
      out
    },
  },
  {
    id: "C37.empty_reason.on_its_own",
    code: "C37",
    run: rows((_, n) => {
      if n.whose.on_its_own is Some(why) && @text.is_blank(why) {
        [("", "on_its_own gives an empty reason: say why")]
      } else {
        []
      }
    }),
  },
  // ---- conditions with a name
  {
    id: "C2.condition_name_twice",
    code: "C2",
    run: w => {
      let first : Map[String, @plan.HeldPlan] = Map([])
      let out = []
      w.conditions(h => {
        match first.get(h.name) {
          None => first[h.name] = h
          Some(f) =>
            if f.of != h.of || f.body != h.body {
              out.push(
                (h.name, "two different conditions have this name: rename one"),
              )
            }
        }
      })
      out
    },
  },
  {
    id: "C2.condition_asks_beside",
    code: "C2",
    run: w => {
      let out = []
      w.conditions(h => {
        h.body.walk(x => {
          if x is IsLive(_, _) {
            out.push(
              (
                "condition \{h.name}",
                "asks another table: a condition only goes by the row itself and the rows it refers to. Ask that beside it, wherever the condition is used, or write it as a policy",
              ),
            )
          }
        })
      })
      out
    },
  },
]

///|
fn parameter(act : String, at : String) -> String {
  "\{act}, parameter \{at}"
}

///|
/// What is told of the type of each item a caller gives; what is in a record is told of the record.
fn taken(
  told : (@plan.TypePlan) -> String?,
) -> (World) -> Array[(String, String)] {
  w => {
    let out = []
    for i in w.interactions {
      for item in i.items {
        if told(item.ty) is Some(what) {
          out.push((parameter(i.name, item.name), what))
        }
      }
    }
    out
  }
}

///|
fn blank_in(word : String) -> (@plan.TypePlan) -> String? {
  ty => {
    if ty.reasons().iter().any(r => r.0 == word && @text.is_blank(r.1)) {
      Some("\{word} gives an empty reason: say why")
    } else {
      None
    }
  }
}

///|
/// What is told of each row a payload names: what follows its place, and the sentence.
fn rows(
  told : (World, @plan.NamedPlan) -> Array[(String, String)],
) -> (World) -> Array[(String, String)] {
  w => {
    let out = []
    for i in w.interactions {
      for n in i.named() {
        for found in told(w, n) {
          out.push(("\{i.name}.\{n.at}\{found.0}", found.1))
        }
      }
    }
    out
  }
}

///|
/// What is told of all that has to hold in each way.
fn ways(
  what_of : (@plan.NamedPlan, @plan.Ast) -> Array[String],
) -> (World) -> Array[(String, String)] {
  rows((_, n) => {
    if nobody(n) {
      return []
    }
    let out = []
    for way in n.whose.ways() {
      for what in what_of(n, way.1) {
        out.push((", \{told(way.0)}", what))
      }
    }
    out
  })
}

///|
/// His own row is asked for, and whoever asks has none.
fn nobody(n : @plan.NamedPlan) -> Bool {
  !(n.who.kind is Account) && n.whose.asks_his()
}

///|
/// The item `fits` names is there, names a row of that entity, and cannot be left out.
fn fits_there(
  n : @plan.NamedPlan,
  other : String,
  there : @plan.BesidePlan,
) -> Bool {
  n.beside
  .iter()
  .any(i => {
    i.name == other &&
    i.ty.points_to() == Some(there.entity) &&
    !i.ty.nullable()
  })
}

///|
/// The rows of other tables it asks for, each with whether there has to be one.
fn looked_for(
  n : @plan.NamedPlan,
  way : @plan.Ast,
) -> Array[(@plan.BesidePlan, Int32)] {
  let out = []
  way.look(line=n.whose.to, me="", x => {
    if x is Row(h, side) {
      out.push((h, side))
    }
  })
  out
}

///|
/// Whether two rows can belong together: one of them refers to the other, or both to a third, however
/// many steps away.
fn World::related(self : World, a : String, b : String) -> String? {
  let (x, y) = (self.refers_to(a), self.refers_to(b))
  if a != b {
    if x.contains(b) {
      return Some(
        "and a \{a} has a \{b} of its own, which may be this one or not",
      )
    }
    if y.contains(a) {
      return Some(
        "and a \{b} has a \{a} of its own, which may be this one or not",
      )
    }
  }
  x
  .iter()
  .find_first(e => e != a && y.contains(e))
  .map(e => "which may be of one \{e} or of two")
}

///|
/// Every entity a row of this one leads to, itself first. What is derived does not count: it only
/// tells how things stand.
fn World::refers_to(self : World, name : String) -> Array[String] {
  let out = [name]
  let mut i = 0
  while i < out.length() {
    if self.by_name.get(out[i]) is Some(e) {
      for c in e.columns {
        if !(c.how is (Derived | Tail(_, _))) &&
          c.ty.points_to() is Some(to) &&
          !out.contains(to) {
          out.push(to)
        }
      }
    }
    i += 1
  }
  out
}
