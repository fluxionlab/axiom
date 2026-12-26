// What the examples here have in common. A layer is what one round of rules does, all of them caused
// by the round before. Every example says what has to be there afterwards, worked out by hand, and is
// done on both databases; the trial does every layer the other way round as well, and stops where
// that ends otherwise.

///|
let start : @m.Time = @m.at_ms(1_750_000_000_000L)

///|
/// A state for all of them. What it stands for is said by the example that uses it.
enum St {
  P
  H
  D
  Z
}

///|
impl @m.Choice for St with fn text(self) {
  match self {
    P => "p"
    H => "h"
    D => "d"
    Z => "z"
  }
}

///|
impl @m.State for St with fn next(self) {
  match self {
    P => [H, D]
    H => [D]
    D => [Z]
    Z => []
  }
}

///|
let all_st : Array[St] = [P, H, D, Z]

///|
fn St::of(text : String) -> St {
  match text {
    "p" => P
    "h" => H
    "d" => D
    _ => Z
  }
}

///|
let no : @m.Refusal = @m.refusal("NOT_FROM_THERE", status=409)

///|
/// `run` on a new database of each kind, and what has to come of it.
async fn on_both(
  name : String,
  expect : String,
  run : async (@app.Store) -> String,
) -> Unit {
  let has_to = (what : String, got : String) => {
    if got != expect {
      fail("\{name}, on \{what}\n  it is   \{got}\n  has to be \{expect}")
    }
  }
  has_to("SQLite", run(@app.sqlite(":memory:")))
  @bench.on_postgres("situations", async fn(url) {
    has_to("PostgreSQL", run(@app.postgres(url)))
  })
}

///|
/// Why the engine has stopped a dispatch, in a few words.
fn stopped_by(why : String) -> String {
  // What came of it the other way round is told in this one, and may be any of those below: that the two ways
  // differ is an error of the engine, whatever the other way has come to.
  if why.contains("ORDER-SHOWS") {
    "BROKEN \{why}"
  } else if why.contains("NEEDS-ORDER") {
    "needs an order"
  } else if why.contains("made by this very dispatch and is removed") {
    "made and removed"
  } else if why.contains("is not there") {
    "read of a row that is gone"
  } else {
    "BROKEN \{why}"
  }
}

///|
/// What came of a dispatch: what `rows` reads afterwards, or in a few words why nothing has.
async fn outcome(
  dispatch : async () -> Unit,
  rows : async () -> String,
) -> String {
  try {
    dispatch()
    rows()
  } catch {
    @app.Broken(why) => stopped_by(why)
    error =>
      if "\{error}".contains("Refused") {
        "refused"
      } else {
        "BROKEN \{error}"
      }
  }
}

///|
/// The rows a statement finds: columns by a blank, rows by a comma.
async fn found(trial : @trial.Trial, sql : String) -> String {
  trial.under().env.driver
  .query(sql, [])
  .map(r => {
    r.values
    .map(v => {
      match v {
        Int(n) => "\{n}"
        Text(s) => s
        Bool(b) => if b { "1" } else { "0" }
        Null => "-"
        _ => "?"
      }
    })
    .join(" ")
  })
  .join(", ")
}

///|
/// The rows that were not held when the first rule had its turn. Every row a rule comes to has to be
/// foreseen, but for those that `found_on_the_way` tells of: they are counted in `tries`, apart from all
/// else, and are no error. A key somebody has changed on the way can only be locked then.
fn held_late(trial : @trial.Trial, tries? : Tries) -> String {
  let (late, let_through) = late_among(
    trial.under().env.program,
    trial.layer_notes(),
  )
  if tries is Some(tries) {
    for _ in 0..<let_through {
      tries.note("held when it was found by what another has written")
    }
  }
  if late is [] {
    ""
  } else {
    "; BROKEN \{late.join(", ")}"
  }
}

///|
/// Of these notes those of a row held late that is an error, and how many rows held late are none.
fn late_among(
  program : @plan.Program,
  notes : Array[String],
) -> (Array[String], Int32) {
  let late = notes.filter(n => n.has_prefix("held late: the row"))
  // Those that were held for another reason, and only told of late, may tell of others too.
  let told = notes.filter(n => n.has_prefix("told of late: the row"))
  let wrong = late.filter(n => !found_on_the_way(program, n, [..late, ..told]))
  (wrong, late.length() - wrong.length())
}

///|
/// Whether the row of this note is held late because it is looked for by a key, and what it is looked for by
/// is written by another rule of the same dispatch. Then the engine may find out which one it is when its
/// turn has come: it holds it then, makes sure of all it has read, and else begins again. And what is told by
/// such a row, as the one it points at, cannot be told before it is found. This one place says so, for the
/// made up rules and for those gone through one by one.
///
/// Every line that asks for the row has to be such a one. `late`: all that is noted as held or told of late.
fn found_on_the_way(
  program : @plan.Program,
  note : String,
  late : Array[String],
) -> Bool {
  for root in program.roots {
    let name = " of \{@debug.to_string(root.root)}"
    guard note.has_suffix(name) else { continue }
    let by = (note : String) => {
      Array::makei(root.rows.length(), i => i).filter(i => {
        note.contains(" line \{i}\{name}")
      })
    }
    let lines = by(note)
    // Whether the row had by this line was only told of late itself, and could be.
    let was_late = (line : Int32) => {
      late.any(other => {
        other != note &&
        by(other).contains(line) &&
        found_on_the_way(program, other, late.filter(n => n != note))
      })
    }
    return !lines.is_empty() &&
      !note.contains("no line") &&
      lines
      .iter()
      .all(i => {
        by_what_another_writes(program, root, i) ||
        (told_by_the_row_of(program, root, i) is Some(line) && was_late(line))
      })
  }
  false
}

///|
/// The columns of the row that has caused it by which this goes, and of those it goes along only the first.
fn read_of_the_event(ast : @plan.Ast) -> Array[String] {
  let out = []
  ast.look(line="", me="", asked => {
    if asked is Column(Some(Event | Was), way) {
      match (way.hops(), way.path) {
        ([hop, ..], _) => out.push(hop.via)
        ([], Some(path)) => out.push(path.column)
        ([], None) => ()
      }
    }
  })
  out
}

///|
/// By the row the rule is about, as it was or as it is afterwards.
fn goes_by_the_host(ast : @plan.Ast) -> Bool {
  let mut out = false
  ast.walk(x => {
    if x is (Cell(Host | After, _) | IdOf(Host | After)) {
      out = true
    }
  })
  out
}

///|
fn step_of(
  program : @plan.Program,
  root : @plan.RootPlan,
  node : Int32,
  rule : String,
) -> @plan.StepPlan? {
  program
  .caused_by(root.root, root.nodes[node])
  .iter()
  .find_first(s => s.name == rule)
}

///|
/// The line that has the row by which this one is told: the one it goes on from, or that of the row a rule is
/// about, where what the rule does to it brings this about, or where it gives a new row what this goes by.
fn told_by_the_row_of(
  program : @plan.Program,
  root : @plan.RootPlan,
  line : Int32,
) -> Int32? {
  let (node, own, read) = match root.rows[line].reach {
    Along(line~, _) | Within(line~, _) => return Some(line)
    Told(node~, ast) => (node, false, read_of_the_event(ast))
    Keyed(node~, key=_, cells) =>
      (node, false, cells.map(c => read_of_the_event(c.value)).flatten())
    Hosts(node~, rule~) =>
      match step_of(program, root, node, rule).map(s => s.host) {
        Some(At(OwnRow)) => (node, true, [])
        Some(At(ById(ast, ..) | ByMaybe(ast, ..)) | Each({ of: ast, .. })) =>
          (node, false, read_of_the_event(ast))
        Some(At(ByKey(cells, ..) | OrBorn(cells, ..))) =>
          (node, false, cells.map(c => read_of_the_event(c.value)).flatten())
        None => return None
      }
    _ => return None
  }
  guard root.nodes[node]
    is {
      entity,
      happens,
      from: Some({ node: before, rule, branch: Arm(arm), effect, .. } as from),
    } &&
    step_of(program, root, before, rule) is Some(step) else {
    return None
  }
  // A new row has a node that says it is born, and one for the state it is born in.
  let by_it = if root.nodes.any(n => n.happens is Born && n.from == Some(from)) {
    happens is (Born | Enters(..)) &&
    step.arms[arm].then is Apply(effects) &&
    effects[effect] is Born(entity=_, cells) &&
    cells.any(c => read.contains(c.column) && goes_by_the_host(c.value))
  } else {
    happens is (Changed(_) | Enters(..) | Removed) &&
    step.entity == entity &&
    (own || !read.is_empty())
  }
  guard by_it else { return None }
  root.rows.search_by(l => l.reach == Hosts(node=before, rule~))
}

///|
/// Whether the row of this line is looked for by a key, and what it is looked for by is written by another
/// rule than the one that has caused it.
fn by_what_another_writes(
  program : @plan.Program,
  root : @plan.RootPlan,
  line : Int32,
) -> Bool {
  let (node, key) = match root.rows[line].reach {
    Keyed(node~, key=_, cells) => (node, cells)
    Hosts(node~, rule~) =>
      match step_of(program, root, node, rule) {
        Some({ host: At(ByKey(cells, ..) | OrBorn(cells, ..)), .. }) =>
          (node, cells)
        _ => return false
      }
    _ => return false
  }
  // Which columns of which entities it is looked for by.
  let read : Array[(String, String)] = []
  for cell in key {
    cell.value.look(line="", me="", asked => {
      if asked is Column(_, way) {
        let mut at = if way.from == "" {
          way.path.map_or("", p => p.from)
        } else {
          way.from
        }
        for hop in way.hops() {
          read.push((at, hop.via))
          at = hop.to
        }
        if way.path is Some(path) {
          read.push((at, path.column))
        }
      }
    })
  }
  // What the rule that has caused it has written itself is known from the start.
  let by = root.nodes[node].from
  for n, other in root.nodes {
    for nth, step in program.caused_by(root.root, other) {
      if by is Some(by) && by.node == n && by.step == nth {
        continue
      }
      for branch in step.branches() {
        guard branch.1 is Apply(effects) else { continue }
        for effect in effects {
          if effect
            is (Set({ column, .. })
            | SetIfGiven({ column, .. })
            | Moves(column~, ..)) &&
            read.contains((step.entity, column)) {
            return true
          }
        }
      }
    }
  }
  false
}

///|
/// One dispatch on a new database. `tables`: which columns of which tables count, in this order.
async fn came(
  name : String,
  expect : String,
  m : @m.Module,
  tables : Array[(String, String)],
  go : async (@trial.Trial) -> Unit,
) -> Unit {
  on_both(name, expect, async fn(store) {
    let trial = @trial.Trial::open([m], store~, starts_at=start) catch {
      @app.Rejected(found) =>
        return "not opened: \{found.map(f => "\{f}").join("; ")}"
    }
    let got = outcome(() => go(trial), async fn() {
      let out = []
      for one in tables {
        out.push(
          found(
            trial,
            "SELECT \{one.1} FROM \{@names.table(one.0)} ORDER BY 1, 2",
          ),
        )
      }
      out.join(" | ")
    })
    let got = "\{got}\{held_late(trial)}"
    trial.close()
    got
  })
}

///|
/// Where it stands among the others that the same cause sets off, or nothing about it.
fn[H, V] at_place(
  step : @m.Step[V],
  place : Int32?,
  _ : @m.Entity[H],
) -> @m.Step[V] {
  match place {
    Some(place) => step.in_turn(place~, by=(_ : @m.Event[H, V]) => [])
    None => step
  }
}

///|
/// The words of an error of the engine have those in them of what the other way round has come to. It is told by
/// itself all the same: a rule that is let through one way and asked for an order the other way is no rule that
/// is asked for an order.
test "that the two ways round differ is an error, whatever the other way has come to" {
  for
    one in [
      (
        "NEEDS-ORDER a ; b meet in Hall 1.sum, and nothing says which of them is first",
        "needs an order",
      ),
      (
        "a: Hall 1 was made by this very dispatch and is removed", "made and removed",
      ),
      ("a: Hall 1 is not there", "read of a row that is gone"),
    ] {
    let (why, told) = one
    assert_eq(stopped_by(why), told)
    let why = "ORDER-SHOWS: the other way round it ends differently (it stops: \{why})"
    assert_eq(stopped_by(why), "BROKEN \{why}")
  }
}
