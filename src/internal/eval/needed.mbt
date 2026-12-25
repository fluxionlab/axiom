///|
/// Which rows it needs, told from which: every reference walked, each once, the shorter before the
/// longer. The rows `is_live` asks of are among them. Both sides of a choice are told, whichever is
/// taken: what to fetch and to hold is settled before anything is computed.
pub fn needed(x : @plan.Ast) -> Array[(@plan.Row, Array[@plan.Hop])] {
  walked(x).filter_map(w => {
    if w.0 is Some(row) {
      Some((row, w.1))
    } else {
      None
    }
  })
}

///|
/// The same told from the row of the caller.
pub fn needed_mine(x : @plan.Ast) -> Array[Array[@plan.Hop]] {
  walked(x).filter_map(w => if w.0 is None { Some(w.1) } else { None })
}

///|
/// A row, as the references that lead to it; none is the row of the caller.
type Place = (@plan.Row?, Array[@plan.Hop])

///|
/// What `Host` and the caller are where a part stands. In a condition with a name `Host` is the row
/// it is said of, in what `is_live` asks the caller is the one it asks about.
priv struct Here {
  host : Place
  me : Place
}

///|
fn walked(x : @plan.Ast) -> Array[Place] {
  let out : Array[Place] = []
  walk(x, { host: (Some(Host), []), me: (None, []), }, out)
  out.sort_by((a, b) => a.1.length().compare(b.1.length()))
  out
}

///|
fn Here::of(self : Here, row : @plan.Row) -> Place {
  if row is Host {
    self.host
  } else {
    (Some(row), [])
  }
}

///|
/// Along these references from there, every row on the way put down.
fn go(from : Place, hops : Array[@plan.Hop], out : Array[Place]) -> Place {
  let all = [..from.1, ..hops]
  for i in from.1.length()..<all.length() {
    let place = (from.0, all[:i + 1].to_owned())
    if !out.contains(place) {
      out.push(place)
    }
  }
  (from.0, all)
}

///|
fn walk(x : @plan.Ast, here : Here, out : Array[Place]) -> Unit {
  match x {
    Cell(row, path) => ignore(go(here.of(row), path.hops, out))
    Mine(path) => ignore(go(here.me, path.hops, out))
    IsLive(who, id) => {
      walk(id, here, out)
      for place in pointed(id, here, out) {
        live(who, place, out)
      }
    }
    Held(h) =>
      walk(h.body, { ..here, host: go(here.of(h.on), h.at, out), }, out)
    Apply(_, parts) =>
      for part in parts {
        walk(part, here, out)
      }
    // Who counts the rows of a set holds its anchor, and has them already.
    HowMany(set) => walk(set.of, here, out)
    IdOf(_)
    | MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_) => ()
    // Of a query, and `value` raises on them.
    Arg(_, _) | IfGiven(_, _) | Beside(_) => ()
  }
}

///|
/// The rows this can be the id of.
fn pointed(id : @plan.Ast, here : Here, out : Array[Place]) -> Array[Place] {
  let end = (from : Place, path : @plan.Path) => {
    match path.ty.points_to() {
      Some(to) =>
        [
          go(
            from,
            [
              ..path.hops,
              {
                via: path.column,
                to,
                maybe: path.ty.nullable(),
                now: path.ty.bare() is Points(_, _),
              },
            ],
            out,
          ),
        ]
      None => []
    }
  }
  match id {
    Cell(row, path) => end(here.of(row), path)
    Mine(path) => end(here.me, path)
    IdOf(row) => [here.of(row)]
    MineId => [here.me]
    Apply(There | Opened, [a]) => pointed(a, here, out)
    Apply(OrElse | OrErased | OrKeep, [a, b]) | Apply(If, [_, a, b]) =>
      [..pointed(a, here, out), ..pointed(b, here, out)]
    Apply(_, _)
    | Claim(_, _)
    | IsLive(_, _)
    | Lit(_)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_)
    | HowMany(_)
    | Held(_)
    | Arg(_, _)
    | IfGiven(_, _)
    | Beside(_) => []
  }
}

///|
/// What is asked of one of this kind, his row being there, and of those he acts for.
fn live(who : @plan.WhoPlan, me : Place, out : Array[Place]) -> Unit {
  let here = { host: (Some(@plan.Row::Host), []), me, }
  for term in who.terms() {
    walk(term.cond, here, out)
  }
  if who.layer is Some({ through, as_, }) {
    for below in pointed(Mine(through), here, out) {
      live(as_, below, out)
    }
  }
}
