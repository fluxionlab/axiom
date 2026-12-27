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
let no : @m.Refusal = @m.refusal("NOT_FROM_THERE")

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
  if why.contains("ORDER-SHOWS") || why.contains("NOT-ASKED-AT-THE-START") {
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
/// Asks for it, and does the same for many at once as well (`@bench.for_many`): that takes no more statements the
/// more there are, and to each comes what comes to one alone. `modules`: what the trial was opened with. An application
/// that is not opened, for not all is said in it, is asked once.
async fn[I, S, U] dispatch(
  trial : @trial.Trial,
  modules : Array[@m.Module],
  what : @m.Interaction[I, S, U],
  by~ : @m.By[U],
  cells : Array[@m.Cell[@m.Plain, @m.Plain, I]],
  tries? : Tries,
) -> Unit {
  if asked_at_the_start(trial) {
    ignore(trial.app().dispatch(what, by~, cells))
    return
  }
  let engine = trial.under()
  let cap = engine.env.cap
  let codes : @code.Codes = Map([])
  for m in modules {
    for key, code in m.codes(cap) {
      codes[key] = code
    }
  }
  let wrong = []
  let done : Result[Unit, Error] = Ok(
    @bench.for_many(
      modules.map(m => m.plan(cap)),
      codes,
      engine,
      what.name,
      by.plan(cap),
      what.payload(cells, cap),
      () => ignore(trial.app().dispatch(what, by~, cells)),
      tells=why => wrong.push(why),
      alone=why => {
        if tries is Some(tries) {
          tries.note("not done for many at once: \{why}")
        }
      },
    ),
  ) catch {
    error => Err(error)
  }
  if wrong is [_, ..] {
    fail("for many at once: \{wrong.join("\n  ")}")
  }
  match done {
    Ok(_) => ()
    Err(error) => raise error
  }
}

///|
/// Opens it, though it may not be said of all rules which is first. That is how it is seen that a dispatch asks for
/// no order that the check at the start has not asked for: it stops with other words then (`stopped_by`).
async fn opened_unsaid(
  modules : Array[@m.Module],
  store : @app.Store,
  both_ways~ : Bool = true,
  numbered~ : Bool = false,
) -> @trial.Trial raise @app.Rejected {
  @trial.Trial::open_as(
    modules,
    @kernel.Cap::for_what_is_unsaid(),
    store~,
    starts_at=start,
    both_ways~,
    numbered~,
  )
}

///|
/// Which rules the check at the start asks the order of, and in what they meet.
fn what_is_asked(trial : @trial.Trial) -> String {
  @meet.judged(trial.under().env.program).asked
  .map(one => {
    let at = one.at.map(kind => kind.text())
    "\{one.who()}: \{at.join(", ")}"
  })
  .join(" | ")
}

///|
/// Whether an application like this is not opened, for it is not said of all its rules which is first.
fn asked_at_the_start(trial : @trial.Trial) -> Bool {
  trial.under().table.asks()
}

///|
/// What is told where only the check at the start asks for an order: with these rows the rules do not meet, and with
/// others they do.
const ONLY_AT_THE_START : String = ", though the start asks for an order"

///|
fn at_the_start(rows : String) -> String {
  "\{rows}\{ONLY_AT_THE_START}"
}

///|
/// The dispatch alone, without what the start asks for: that is what is worked out by hand.
fn of_the_dispatch(outcome : String) -> String {
  outcome.strip_suffix(ONLY_AT_THE_START).map_or(outcome, x => x.to_owned())
}

///|
/// The same outcome for a check that works out by hand only that it stops: what was made here and is removed again is
/// refused there. Whether the start asks for an order stays told.
fn made_and_removed_is_refused(outcome : String) -> String {
  match outcome.strip_prefix("made and removed") {
    Some(rest) => "refused\{rest}"
    None => outcome
  }
}

///|
/// What came of a dispatch: what `rows` reads afterwards, or in a few words why nothing has. And whether the
/// application would not even have been opened, for an order that this dispatch does not ask for.
async fn outcome(
  trial : @trial.Trial,
  dispatch : async () -> Unit,
  rows : async () -> String,
  asks~ : String = "",
) -> String {
  let got = came_to(dispatch, rows)
  if asks != "" {
    let asked = what_is_asked(trial)
    if asked != asks {
      return "BROKEN \{got}; the start asks for: \{asked}"
    }
  }
  if got != "needs an order" &&
    !got.has_prefix("BROKEN") &&
    asked_at_the_start(trial) {
    "\{got}\{ONLY_AT_THE_START}"
  } else {
    got
  }
}

///|
async fn came_to(
  dispatch : async () -> Unit,
  rows : async () -> String,
) -> String {
  try {
    dispatch()
    rows()
  } catch {
    @app.Broken(why) | @run.Broken(why) => stopped_by(why)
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
  let (late, by_its_key, by_such_a_row) = late_among(
    trial.under().env.program,
    trial.layer_notes(),
  )
  if tries is Some(tries) {
    for _ in 0..<by_its_key {
      tries.note(
        "held late, for the key it is found by cannot be told from the start",
      )
    }
    for _ in 0..<by_such_a_row {
      tries.note("held late, for it is told by a row that is found late")
    }
  }
  if late is [] {
    ""
  } else {
    "; BROKEN \{late.join(", ")}"
  }
}

///|
/// Of these notes those of a row held late that is an error; and how many rows held late are none, for they are
/// found by a key that cannot be told from the start, or for they are told by a row that is.
fn late_among(
  program : @plan.Program,
  notes : Array[String],
) -> (Array[String], Int32, Int32) {
  let late = notes.filter(n => n.has_prefix("held late: the row"))
  // Those that were held for another reason, and only told of late, may tell of others too.
  let told = notes.filter(n => n.has_prefix("told of late: the row"))
  let wrong = []
  let mut by_its_key = 0
  let mut by_such_a_row = 0
  for note in late {
    match found_on_the_way(program, note, [..late, ..told]) {
      None => wrong.push(note)
      Some(ByItsKey) => by_its_key += 1
      Some(BySuchARow) => by_such_a_row += 1
    }
  }
  (wrong, by_its_key, by_such_a_row)
}

///|
/// Why a row may be held late.
#derive(Eq, Debug)
priv enum FoundLate {
  ByItsKey
  BySuchARow
}

///|
/// Whether the row of this note is held late because it is looked for by a key, and it cannot be told from the
/// start what that will be: it goes by what a rule of the same dispatch changes. Then the engine may find out
/// which one it is when its turn has come: it holds it then, makes sure of all it has read, and else begins
/// again. And what is told by such a row, as the one it points at, cannot be told before it is found. This one
/// place says so, for the made up rules and for those gone through one by one.
///
/// Every line that asks for the row has to be such a one. `late`: all that is noted as held or told of late.
fn found_on_the_way(
  program : @plan.Program,
  note : String,
  late : Array[String],
) -> FoundLate? {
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
        found_on_the_way(program, other, late.filter(n => n != note)) is Some(_)
      })
    }
    guard !lines.is_empty() && !note.contains("no line") else { return None }
    if lines.iter().all(i => by_an_untold_key(program, root, i)) {
      return Some(ByItsKey)
    }
    guard lines
      .iter()
      .all(i => {
        by_an_untold_key(program, root, i) ||
        (told_by_the_row_of(program, root, i) is Some(line) && was_late(line))
      }) else {
      return None
    }
    return Some(BySuchARow)
  }
  None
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
    Along(line~, _) | Through(line~, _) | Within(line~, _) => return Some(line)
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
/// One dispatch on a new database. `tables`: which columns of which tables count, in this order. `asks`: for which
/// orders the start has to ask, where that is told.
async fn came(
  name : String,
  expect : String,
  m : @m.Module,
  tables : Array[(String, String)],
  go : async (@trial.Trial) -> Unit,
  asks~ : String = "",
) -> Unit {
  on_both(name, expect, async fn(store) {
    let trial = opened_unsaid([m], store) catch {
      @app.Rejected(found) =>
        return "not opened: \{found.map(f => "\{f}").join("; ")}"
    }
    let got = outcome(trial, asks~, () => go(trial), async fn() {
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
/// Where it stands among the others that meet in a row of this pen, whichever row it is about, or nothing about it.
fn[E, H, V] in_its_turn(
  pen : @m.Pen[E],
  place : Int32?,
  cases : @m.Cases[H, V],
) -> @m.Cases[H, V] {
  match place {
    Some(place) => pen.in_turn(place~, cases)
    None => cases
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
