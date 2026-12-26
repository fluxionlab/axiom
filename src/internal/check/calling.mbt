///|
/// What can be told of who may call, and of the interactions as far as they are declared.
let calling : Array[Rule] = [
  // ---- names
  {
    id: "C2.interaction_name_twice",
    code: "C2",
    run: w => {
      again(w.interactions.map(i => i.name), names=false).map(x => {
        (x, "two interactions have this name: rename one")
      })
    },
  },
  {
    id: "C2.caller_name_twice",
    code: "C2",
    run: w => {
      w.kinds
      .filter(k => w.used.iter().any(u => u.name == k.name && !u.same_kind(k)))
      .map(k => (k.name, "two kinds of caller have this name: rename one"))
    },
  },
  {
    id: "C2.only_name_twice",
    code: "C2",
    run: w => {
      let first : Map[String, @plan.OnlyPlan] = Map([])
      let out = []
      for u in w.used {
        for o in u.only {
          let name = "\{u.name}/\{o.name}"
          match first.get(name) {
            None => first[name] = o
            Some(f) =>
              if f != o {
                out.push(
                  (
                    name, "stands for two different conditions: one name in only means one thing",
                  ),
                )
              }
          }
        }
      }
      out
    },
  },
  {
    id: "C2.claim_two_types",
    code: "C2",
    run: w => {
      again(w.claims().map(c => c.0), names=false).map(x => {
        ("claim \{x}", "is declared with two different types or marks")
      })
    },
  },
  // ---- what is used is what is in a module
  {
    id: "C2.entity_two_shapes",
    code: "C2",
    run: w => {
      let out = []
      let used = (e : @plan.EntityPlan) => {
        if w.by_name.get(e.name) is Some(there) && there != e {
          out.push(
            (
              e.name,
              "this entity is declared in two shapes: the one in a module is \{@words.Teller::new().entity(there)}, the one used is \{@words.Teller::new().entity(e)}",
            ),
          )
        }
      }
      for u in w.used {
        if u.of is Some(e) {
          used(e)
        }
      }
      w.in_hand.each(x => used(x.1))
      for p in w.places {
        p.ast.walk(x => if x is Beside({ used: Some(e), .. }) { used(e) })
      }
      out
    },
  },
  {
    id: "C2.column_of_other",
    code: "C2",
    run: asked((_, read, path) => {
      let of = read.of()
      if path.from == of {
        None
      } else if of == "" {
        Some(
          "\{path.from}.\{path.text()} is used where there is no row to read it of",
        )
      } else {
        Some(
          "\{path.from}.\{path.text()} is used on \{of}, and is not a column of it",
        )
      }
    }),
  },
  {
    id: "C2.asked_differs",
    code: "C2",
    run: asked((w, read, path) => {
      guard path.from == read.of() else { None }
      w
      .differs(read, path)
      .map(where_ => {
        "\{where_} is not as declared in its module: the type, the marks or the owner differ"
      })
    }),
  },
  // ---- who a row is stamped with
  {
    id: "C15.stamp_not_there",
    code: "C15",
    run: w => {
      let out = []
      for i in w.interactions {
        let there = i.who.layers().filter_map(l => l.of.map(e => e.name))
        for used in i.appends {
          guard w.by_name.get(used) is Some(e) else { continue }
          for stamp in stamps(e) {
            let (column, kind) = stamp
            if !there.contains(kind) {
              out.push(
                (
                  "\{e.name}.\{column}",
                  "stamps the caller as \{kind}, but \{i.name} is not only for \{kind}: use may_caller, or let only \{kind} ask",
                ),
              )
            }
          }
        }
      }
      out
    },
  },
  {
    // The same of a row that a rule makes: whoever has set it all off is the one who is stamped, and where
    // something falls due or an answer has come nobody has.
    id: "C15.nobody_to_stamp",
    code: "C15",
    run: w => {
      let out = []
      if !w.entities.iter().any(e => stamps(e) is [_, ..]) {
        return out
      }
      for tree in @locks.trees(w.program) {
        let asked = if tree.root is Asked(name) {
          w.interactions.iter().find_first(i => i.name == name)
        } else {
          None
        }
        let there = asked.map_or([], i => {
          i.who.layers().filter_map(l => l.of.map(e => e.name))
        })
        for node in tree.nodes {
          // What the decision itself makes is told above.
          guard node.plan.happens is Born &&
            node.by >= 0 &&
            w.by_name.get(node.plan.entity) is Some(e) else {
            continue
          }
          let rule = tree.doings[node.by].step().name
          for stamp in stamps(e) {
            let (column, kind) = stamp
            if !there.contains(kind) {
              let nobody = match asked {
                Some(i) =>
                  "\{i.name}, which leads to it, is not only for \{kind}"
                None => "it is done too where nobody calls"
              }
              let found = (
                "\{e.name}.\{column}",
                "stamps the caller as \{kind}, and \{rule} makes such a row: \{nobody}. Use may_caller, or make it only where a \{kind} calls",
              )
              if !out.contains(found) {
                out.push(found)
              }
            }
          }
        }
      }
      out
    },
  },
  {
    id: "C38.two_kinds_on_one_table",
    code: "C38",
    run: w => {
      let out = []
      for n, k in w.kinds {
        guard k.of is Some(of) else { continue }
        for other in w.kinds[:n] {
          if other.of is Some(o) && o.name == of.name {
            out.push(
              (
                of.name,
                "\{other.name} and \{k.name} are both callers of it: one entity is at most one kind of caller",
              ),
            )
          }
        }
      }
      out
    },
  },
  {
    id: "C40.live_asks_claim",
    code: "C40",
    run: w => {
      let out = []
      for p in w.places {
        p.ast.walk(x => {
          guard x is IsLive(other, _) else { return }
          for asked in other.counted_by() {
            asked.cond.walk(y => {
              if y is Claim(claim, _) {
                out.push(
                  (
                    other.name,
                    "live= asks claim \{claim}, which cannot be asked for somebody else: is_live cannot be used",
                  ),
                )
              }
            })
          }
        })
      }
      out
    },
  },
  // ---- when he no longer counts
  {
    id: "C35.live_and_never",
    code: "C35",
    run: accounts((k, _) => {
      if k.never_stops is Some(_) && !(k.live is []) {
        ["has live= and is also said never to stop: keep one of the two"]
      } else {
        []
      }
    }),
  },
  {
    id: "C35.never_yet_erased",
    code: "C35",
    run: accounts((k, of) => {
      if k.never_stops is Some(_) {
        erasing(of).map(s => {
          "is said never to stop, and yet \{of.name}.\{s.0} \{s.1} erases him: write live="
        })
      } else {
        []
      }
    }),
  },
  {
    id: "C35.when_no_longer",
    code: "C35",
    run: accounts((k, of) => {
      let may = of.changing().map(c => c.name)
      if k.never_stops is None && k.live is [] && may is [_, ..] {
        [
          "when does a \{of.name} no longer count? His own row changes (\{may.join(", ")}): write live=.., or, if never, never_stops=why",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C35.live_always_holds",
    code: "C35",
    run: accounts((k, of) => {
      if k.never_stops is None && !(k.live is []) && always(k, of) {
        [
          "live= holds for every one: it does not say when one no longer counts. If never, write never_stops=why",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C35.erased_still_counts",
    code: "C35",
    run: accounts((k, of) => {
      // Where live= is empty or always holds, that is what is told.
      if k.never_stops is Some(_) || always(k, of) {
        return []
      }
      erasing(of)
      .filter(s => k.counts([s]) != Some(false))
      .map(s => {
        "\{of.name}.\{s.0} \{s.1} erases him, and he still counts: live= has to leave that state out"
      })
    }),
  },
  // ---- those let through all the same
  {
    id: "C35.waives_nothing",
    code: "C35",
    run: waivers((u, v) => {
      if v.codes is [] && u.codes() is ([_, ..] as codes) {
        [
          "even_if_not_live does not say which codes it lets through; live= has: \{codes.join(", ")}",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C35.waives_nothing_no_codes",
    code: "C35",
    run: waivers((u, v) => {
      if v.codes is [] && u.codes() is [] {
        [
          "even_if_not_live does not say which codes it lets through; live= has none",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C35.waives_unknown",
    code: "C35",
    run: waivers((u, v) => {
      let codes = u.codes()
      if codes is [] {
        return []
      }
      v.codes
      .filter(c => !codes.contains(c))
      .map(c => {
        "even_if_not_live names \{c}, which is no code of live=; live= has: \{codes.join(", ")}"
      })
    }),
  },
  {
    id: "C35.waives_unknown_no_codes",
    code: "C35",
    run: waivers((u, v) => {
      if u.codes() is [] {
        v.codes.map(c => {
          "even_if_not_live names \{c}, which is no code of live=; live= has none"
        })
      } else {
        []
      }
    }),
  },
  {
    // Whoever writes it means something by it, and it would do nothing.
    id: "C35.waives_for_another",
    code: "C35",
    run: w => {
      let out = []
      for p in w.places {
        p.ast.walk(x => {
          if x is IsLive({ name, waiver: Some(_), .. }, _) {
            out.push(
              (
                p.at,
                "is_live is asked of \{name} with even_if_not_live, which is for where he comes himself and changes nothing here: ask it of \{name} without that. If one who no longer counts will do here as well, write that in the condition",
              ),
            )
          }
        })
      }
      out
    },
  },
  // ---- free text in the credentials
  {
    id: "C41.claim_personal_and_not",
    code: "C41",
    run: claims(ty => {
      if ty.said_both() {
        Some(
          "is said to be personal and also not personal: keep one of the two",
        )
      } else {
        None
      }
    }),
  },
  {
    id: "C41.claim_personal_inside",
    code: "C41",
    run: claims(ty => {
      if ty.personal_inside() || ty.holds_personal() {
        Some(
          "holds personal data inside, and the claim as a whole is not marked: write personal(the whole type)",
        )
      } else {
        None
      }
    }),
  },
  // ---- reasons
  {
    id: "C37.empty_reason.never_stops",
    code: "C37",
    run: accounts((k, _) => {
      if k.never_stops is Some(why) && @text.is_blank(why) {
        ["never_stops gives an empty reason: say why"]
      } else {
        []
      }
    }),
  },
  {
    id: "C37.empty_reason.even_if_not_live",
    code: "C37",
    run: waivers((_, v) => {
      if @text.is_blank(v.why) {
        ["even_if_not_live gives an empty reason: say why"]
      } else {
        []
      }
    }),
  },
  {
    id: "C37.empty_reason.not_personal_claim",
    code: "C37",
    run: claims(ty => {
      if ty
        .reasons()
        .iter()
        .any(r => r.0 == "not_personal" && @text.is_blank(r.1)) {
        Some("not_personal gives an empty reason: say why")
      } else {
        None
      }
    }),
  },
]

///|
/// Every claim asked anywhere, once for each type it is asked with.
fn World::claims(self : World) -> Array[(String, @plan.TypePlan)] {
  let out = []
  for p in self.places {
    p.ast.walk(x => {
      if x is Claim(name, ty) && !out.contains((name, ty)) {
        out.push((name, ty))
      }
    })
  }
  out
}

///|
fn claims(
  told : (@plan.TypePlan) -> String?,
) -> (World) -> Array[(String, String)] {
  w => w.claims().filter_map(c => told(c.1).map(what => ("claim \{c.0}", what)))
}

///|
/// What is told of each kind that signs in. One that acts through a row has the one below it asked.
fn accounts(
  told : (@plan.WhoPlan, @plan.EntityPlan) -> Array[String],
) -> (World) -> Array[(String, String)] {
  w => {
    let out = []
    for k in w.kinds {
      guard k.of is Some(used) && k.layer is None else { continue }
      let of = w.by_name.get(used.name).unwrap_or(used)
      for what in told(k, of) {
        out.push((k.name, what))
      }
    }
    out
  }
}

///|
fn waivers(
  told : (@plan.WhoPlan, @plan.WaiverPlan) -> Array[String],
) -> (World) -> Array[(String, String)] {
  w => {
    let out = []
    for u in w.used {
      if u.waiver is Some(v) {
        for what in told(u, v) {
          out.push((u.name, what))
        }
      }
    }
    out
  }
}

///|
/// What is told of each column that is asked anywhere: how it is read, and the column.
fn asked(
  told : (World, @plan.ReadPlan, @plan.Path) -> String?,
) -> (World) -> Array[(String, String)] {
  w => {
    let out = []
    for p in w.places {
      p.look(x => {
        if x is Column(_, { path: Some(path), .. } as read) &&
          told(w, read, path) is Some(what) {
          out.push((p.at, what))
        }
      })
    }
    out
  }
}

///|
/// Where a path first meets a column that is not in the module as the author had it in hand.
fn World::differs(
  self : World,
  read : @plan.ReadPlan,
  path : @plan.Path,
) -> String? {
  // An item of what is given is no column. From the row it names on, all are.
  let (from, hops) = match (read.given, read.hops()) {
    (false, hops) => (read.from, hops)
    (true, [first, .. rest]) => (first.to, rest.to_owned())
    (true, []) => return None
  }
  // That an entity is in no module is told by itself.
  guard self.by_name.get(from) is Some(first) else { None }
  let mut at = first
  for hop in hops {
    guard at.column(hop.via) is Some(c) && c.ty.points_to() == Some(hop.to) else {
      return Some("\{at.name}.\{hop.via}")
    }
    guard self.by_name.get(hop.to) is Some(next) else { return None }
    at = next
  }
  match at.column(path.column) {
    Some(c) if told_as(c.ty, path.hops).contains(path.ty) => None
    _ => Some("\{at.name}.\{path.column}")
  }
}

///|
/// What a column of this type may be told as at the end of this way. Each reference on it that may be absent
/// makes the value one that may be, whatever is beyond: once more, or not where it may be absent already.
/// The way does not say which of the two was written, so both will do; read, they are the same.
fn told_as(
  ty : @plan.TypePlan,
  hops : Array[@plan.Hop],
) -> Array[@plan.TypePlan] {
  let mut all = [ty]
  for hop in hops {
    if !hop.maybe {
      continue
    }
    let before : Array[@plan.TypePlan] = []
    for beyond in all {
      let ways : Array[@plan.TypePlan] = [Opt(beyond), beyond.apart()]
      if beyond is Opt(_) {
        ways.push(beyond)
      }
      for way in ways {
        if !before.contains(way) {
          before.push(way)
        }
      }
    }
    all = before
  }
  all
}

///|
/// The columns that have to be stamped with whoever calls, each with the kind he has to be of.
fn stamps(e : @plan.EntityPlan) -> Array[(String, String)] {
  e.columns.filter_map(c => {
    if c.how is Caller(kind) && !c.ty.nullable() {
      Some((c.name, kind))
    } else {
      None
    }
  })
}

///|
/// The states that erase him, each with its column.
fn erasing(of : @plan.EntityPlan) -> Array[(String, String)] {
  let out = []
  for c in of.columns {
    if c.how is State(s) {
      out.append(s.erases.map(x => (c.name, x)))
    }
  }
  out
}

///|
/// `live` holds whatever state he is in.
fn always(k : @plan.WhoPlan, of : @plan.EntityPlan) -> Bool {
  let mut ways : Array[Array[(String, String)]] = [[]]
  for c in of.columns {
    if c.how is State(s) && k.asks_own(c.name) {
      // Nobody writes this many; past it the check gives up and refuses nothing.
      if ways.length() * s.all.length() > 1000 {
        return false
      }
      ways = ways.map(way => s.all.map(x => [..way, (c.name, x)])).flatten()
    }
  }
  ways.iter().all(way => k.counts(way) == Some(true))
}
