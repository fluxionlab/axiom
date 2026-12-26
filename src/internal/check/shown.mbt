// What a query lets out. A policy says which columns it shows, and nothing else is to be had: not
// handed over, and not found out by what comes back when an argument is changed.

///|
/// Every query, those a wait stands on among them, each once.
fn World::queries(self : World) -> Array[@plan.QueryPlan] {
  let out = self.program.queries.copy()
  for w in self.program.waits {
    if !out.contains(w.query) {
      out.push(w.query)
    }
  }
  out
}

///|
/// The names of the policies that do not show this column, in words; none where all of them do.
fn hidden_by(under : Array[@plan.PolicyPlan], path : @plan.Path) -> String? {
  match under.filter(p => !p.gives(path)).map(p => p.name) {
    [] => None
    [one] => Some("the policy \{one} does not show it")
    all => Some("the policies \{listed(all)} do not show it")
  }
}

///|
/// The name of a column as the author knows it.
fn told_path(entity : String, path : @plan.Path) -> String {
  "\{entity}.\{path.text()}"
}

///|
let shown : Array[Rule] = [
  {
    // Whoever is let through by this policy alone would be given it all the same.
    id: "C70.hands_over_hidden",
    code: "C70",
    run: w => {
      let out = []
      for q in w.queries() {
        for show in q.shows {
          let (path, what) : (@plan.Path, String) = match show.what {
            Column(path, if_visible=false) => (path, told_path(q.entity, path))
            Version(Some(path)) =>
              (path, "the version of \{told_path(q.entity, path)}")
            // The id and the version go with any row that is handed over at all, see below.
            Id | Version(None) | Column(_, if_visible=true) | Told(_, _) =>
              continue
          }
          if hidden_by(q.under, path) is Some(why) {
            let help = if show.what is Column(_, ..) {
              ": show it there, or write shows_if_visible, which says whether he may see it, or leave it out"
            } else {
              ": show it there, or leave it out"
            }
            out.push(
              (q.name, "hands over \{what} as \{show.name}, and \{why}\{help}"),
            )
          }
        }
      }
      out
    },
  },
  {
    // Its rows can be counted. A row alone, or a page that says where the next one starts, tells more.
    id: "C70.hands_over_rows",
    code: "C70",
    run: w => {
      let out = []
      for q in w.queries() {
        for p in q.under {
          if p.shows.is_empty() && !p.only_to_exclude && !q.shows.is_empty() {
            out.push(
              (
                q.name,
                "hands over rows, and the policy \{p.name} shows nothing, so that they can only be counted: show something there, or count them by a query without shows",
              ),
            )
          }
        }
      }
      out
    },
  },
  {
    id: "C70.goes_by_hidden",
    code: "C70",
    run: w => {
      let out = []
      for q in w.queries() {
        let see = (x : @plan.Ast, what : String, chooses : Bool) => {
          for one in x.goes_by() {
            // Where it hangs on an argument that may be left out, it is asked once he has given it, by
            // the policies that apply to him.
            guard one.beside is None && one.if_given.is_empty() else {
              continue
            }
            if hidden_by(q.under, one.path) is Some(why) {
              let help = if chooses {
                "Where only such rows are for him, say it in allows(..) of the policy and not here; or show it there; or write visible_or, which says what counts where he may not see it"
              } else {
                "Show it there, or write visible_or, which says what counts where he may not see it"
              }
              out.push(
                (
                  q.name,
                  "\{what} \{told_path(q.entity, one.path)}, and \{why}: he could tell it from what comes back. \{help}",
                ),
              )
            }
          }
        }
        see(q.where_, "chooses its rows by", true)
        match q.order {
          Sorted(by) => by.each(s => see(s.by, "orders its rows by", false))
          Nearest(by, to~, ..) => {
            see(by, "orders its rows by", false)
            see(to, "orders its rows by", false)
          }
          // Of the order he has chosen it is asked when he has, by the policies that apply to him.
          Chosen(_, _) => ()
        }
        for show in q.shows {
          if show.what is Told(x, _) {
            see(x, "works out \{show.name} from", false)
          }
        }
      }
      out
    },
  },
  {
    // What is asked of another table goes by the policies there, as if he had asked a query of it.
    id: "C70.asks_hidden_beside",
    code: "C70",
    run: w => {
      let out = []
      for q in w.queries() {
        for x in asked_by(q) {
          for one in x.goes_by() {
            guard one.beside is Some(b) && b.under is Some(under) else {
              continue
            }
            // Of one that only leaves rows out something else is asked, see below.
            let under = under.filter(p => !p.only_to_exclude)
            if hidden_by(under, one.path) is Some(why) {
              out.push(
                (
                  q.name,
                  "asks for rows of \{b.entity} by \{told_path(b.entity, one.path)}, and \{why}: he could tell it from what comes back. Where only such rows are for him, say it in allows(..) of the policy and not here; or show it there",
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
    id: "C70.asks_who_counts",
    code: "C70",
    run: w => {
      let out = []
      for q in w.queries() {
        if asked_by(q).iter().any(x => x.asks_who_counts()) {
          out.push(
            (
              q.name,
              "asks with is_live(..) whether somebody still counts whom no column names: whoever asks could name one after the other. Ask it of a column that is shown, or say it in allows(..) of the policy",
            ),
          )
        }
      }
      out
    },
  },
  {
    // It is for whoever has the value already: without it he is given them all, one after the other.
    id: "C70.value_not_asked",
    code: "C70",
    run: w => {
      let out = []
      let say = (at : String, p : @plan.PolicyPlan, path : @plan.Path) => {
        out.push(
          (
            at,
            "goes by the policy \{p.name}, which is only for whoever has \{told_path(p.entity, path)} already (only_by), and does not ask that it equals an argument that is always given",
          ),
        )
      }
      for q in w.queries() {
        for p in q.under {
          for path in p.only_by {
            if !q.where_.asks_that_equals(Line, path) {
              say(q.name, p, path)
            }
          }
        }
        for x in asked_by(q) {
          x.walk(x => {
            if x is Beside(b) {
              for p in b.under.unwrap_or([]) {
                for path in p.only_by {
                  if !b.where_.asks_that_equals(Beside(b.number), path) {
                    say(q.name, p, path)
                  }
                }
              }
            }
          })
        }
        // He names a row by its id there, and not by the value.
        for arg in q.args {
          for p in arg.visible_by.unwrap_or([]) {
            for path in p.only_by {
              say("\{q.name}.\{arg.name}", p, path)
            }
          }
        }
      }
      out
    },
  },
  {
    // Nothing is seen by it. Where it is not negated, or stands among those of a query, it lets him see.
    id: "C70.excludes_nothing",
    code: "C70",
    run: w => {
      let out = []
      let say = (at : String, p : @plan.PolicyPlan, what : String) => {
        out.push(
          (
            at,
            "\{what} the policy \{p.name}, which is only there to leave rows out (only_to_exclude): it stands in a has_visible(..) that is negated, and that asks nothing by an argument",
          ),
        )
      }
      let look = (at : String, line : String, x : @plan.Ast) => {
        x.look(line~, me="", asking => {
          if asking is Row(b, side) {
            for p in b.under.unwrap_or([]) {
              let mut by_argument = false
              b.where_.walk(x => if x is Arg(_, _) { by_argument = true })
              if p.only_to_exclude &&
                (side != -1 || b.asked is HowMany || by_argument) {
                say(at, p, "asks by")
              }
            }
          }
        })
      }
      for q in w.queries() {
        q.under.each(p => if p.only_to_exclude { say(q.name, p, "goes by") })
        for arg in q.args {
          for p in arg.visible_by.unwrap_or([]) {
            if p.only_to_exclude {
              say("\{q.name}.\{arg.name}", p, "goes by")
            }
          }
        }
        asked_by(q).each(x => look(q.name, q.entity, x))
      }
      w.program.policies.each(p => look(p.name, p.entity, p.where_))
      out
    },
  },
]

///|
/// Everything a query asks: which rows, in which order, and what is worked out. It is taken apart by its
/// fields, so that one that is added does not compile until it is said here whether it asks something.
fn asked_by(query : @plan.QueryPlan) -> Array[@plan.Ast] {
  let {
    name: _,
    entity: _,
    under: _,
    args: _,
    shows,
    where_,
    order,
    at_most: _,
    on_record: _,
  } = query
  let out = [where_]
  match order {
    Sorted(by) => by.each(s => out.push(s.by))
    Chosen(_, ways) => ways.each(way => way.1.each(s => out.push(s.by)))
    Nearest(by, to~, ..) => {
      out.push(by)
      out.push(to)
    }
  }
  for show in shows {
    match show.what {
      Told(x, _) => out.push(x)
      Id | Version(_) | Column(_, ..) => ()
    }
  }
  out
}
