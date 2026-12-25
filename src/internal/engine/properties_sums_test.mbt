// What is computed from other rows stands there as if it were worked out from them anew, after
// every dispatch: a long row of dispatches made up at random, and after each one all of it is
// worked out again from what is stored.

///|
let leaf_in : @plan.Ast = same(
  cell(Line, "Leaf", "state", OneOf(["In", "Out"])),
  Lit(Choice("In")),
)

///|
/// Leaves hang on a branch, and each names another branch as well; branches hang on a tree, and what
/// is computed for a tree goes by what is computed for its branches.
let trees : @plan.Program = {
  let branch = (name : String, formula : @plan.FormulaPlan, where_ : @plan.Ast) => @plan.DerivedPlan::{
    entity: "Branch",
    column: name,
    formula,
    source: "Leaf",
    by: "branch",
    where_,
  }
  let tree = (name : String, formula : @plan.FormulaPlan, where_ : @plan.Ast) => @plan.DerivedPlan::{
    entity: "Tree",
    column: name,
    formula,
    source: "Branch",
    by: "tree",
    where_,
  }
  let n = cell(Line, "Leaf", "n", Int)
  let at = cell(Line, "Leaf", "at", Int)
  let sum = cell(Line, "Branch", "sum", Int)
  let ask = (name, items, step) => @plan.AskPlan::{
    ..pay_out,
    name,
    items,
    checks: [],
    once: None,
    outcome: Done(ignoring=[]),
    appends: [],
    decides: false,
    steps: [step],
  }
  let from = arm => @plan.FromPlan::{
    node: 0,
    rule: "turns",
    step: 0,
    branch: Arm(arm),
    effect: 0,
  }
  let what = cell(Event, "Turn", "what", Int)
  let when = (i : Int64) => @plan.GuardPlan::When(same(what, number(i)))
  let gone = refusal("not_found", status=404)
  let moves = (from, to) => {
    @plan.EffectPlan::Moves(
      column="state",
      from=[from],
      to~,
      or_refuse=refusal("there_already"),
    )
  }
  let up = hop("tree", "Tree")
  {
    ..@plan.Program::empty(),
    entities: [
      user,
      {
        name: "Tree",
        columns: [
          column("sum", Int, Derived),
          column("full", Int, Derived),
          column("newest", Opt(Int), Derived),
          column("oldest", Opt(Int), Derived),
        ],
      },
      {
        name: "Branch",
        columns: [
          column("tree", Id("Tree"), Link),
          column("at", Int, Fixed),
          column("count", Int, Derived),
          column("sum", Int, Derived),
          column("all", Int, Derived),
          column("last", Opt(Int), Derived),
          column("first", Opt(Int), Derived),
          column("named", Int, Derived),
        ],
      },
      {
        name: "Leaf",
        columns: [
          column("branch", Id("Branch"), Link),
          column("other", Id("Branch"), Link),
          column("n", Int, Mutable),
          column("at", Int, Fixed),
          state("state", ["In", "Out"], ["In"], [
            ("In", ["Out"]),
            ("Out", ["In"]),
          ]),
        ],
      },
    ],
    limits: [
      limits("User"),
      limits("Tree"),
      limits("Branch"),
      limits("Leaf", on_remove=Map([("branch", RemoveToo)])),
    ],
    derived: [
      branch("count", Count, leaf_in),
      branch("sum", Sum(n), leaf_in),
      branch("all", Sum(n), yes),
      branch("last", Latest(value=n, by=at), leaf_in),
      branch("first", Earliest(value=n, by=at), leaf_in),
      { ..branch("named", Sum(n), yes), by: "other", },
      tree("sum", Sum(sum), yes),
      tree("full", Count, Apply(Less, [number(10L), sum])),
      tree("newest", Latest(value=sum, by=cell(Line, "Branch", "at", Int)), yes),
      tree(
        "oldest",
        Earliest(value=sum, by=cell(Line, "Branch", "at", Int)),
        yes,
      ),
    ],
    asks: [
      ask(
        "Turn",
        [item("leaf", Id("Leaf")), item("what", Int), item("n", Int)],
        {
          ..step(
            "turns",
            "Leaf",
            At(
              ById(
                cell(Event, "Turn", "leaf", Id("Leaf")),
                missing=Refuse(gone),
              ),
            ),
            [],
          ),
          arms: [
            {
              if_: when(0L),
              then: Apply([Set(put("n", cell(Event, "Turn", "n", Int)))]),
            },
            { if_: when(1L), then: Apply([moves("In", "Out")]), },
            { if_: when(2L), then: Apply([moves("Out", "In")]), },
            { if_: Otherwise, then: Apply([Remove]), },
          ],
        },
      ),
      ask(
        "Grow",
        [
          item("branch", Id("Branch")),
          item("other", Id("Branch")),
          item("n", Int),
          item("at", Int),
        ],
        step(
          "grows",
          "Branch",
          At(
            ById(
              cell(Event, "Grow", "branch", Id("Branch")),
              missing=Refuse(gone),
            ),
          ),
          [
            Born(entity="Leaf", [
              put("branch", cell(Event, "Grow", "branch", Id("Branch"))),
              put("other", cell(Event, "Grow", "other", Id("Branch"))),
              put("n", cell(Event, "Grow", "n", Int)),
              put("at", cell(Event, "Grow", "at", Int)),
              put("state", Lit(Choice("In"))),
            ]),
          ],
        ),
      ),
      ask(
        "Cut",
        [item("branch", Id("Branch"))],
        step(
          "cuts",
          "Branch",
          At(
            ById(
              cell(Event, "Cut", "branch", Id("Branch")),
              missing=Refuse(gone),
            ),
          ),
          [Remove],
        ),
      ),
    ],
    roots: [
      {
        root: Asked("Turn"),
        nodes: [
          node("Turn", Asked),
          node("Leaf", Changed(["n"]), from=from(0)),
          node("Leaf", Changed(["state"]), from=from(1)),
          node("Leaf", Enters(column="state", state="Out"), from=from(1)),
          node("Leaf", Changed(["state"]), from=from(2)),
          node("Leaf", Enters(column="state", state="In"), from=from(2)),
          node("Leaf", Removed, from=from(3)),
        ],
        rows: [
          lock("User", Layer(0), Share, Caller),
          lock("Leaf", Item("leaf"), Strong, Host),
          lock("Branch", Along(line=1, hop("branch", "Branch")), Change, Total),
          lock("Branch", Along(line=1, hop("other", "Branch")), Change, Total),
          lock("Tree", Along(line=2, up), Change, TotalUp),
          lock("Tree", Along(line=3, up), Change, TotalUp),
        ],
        keys: [],
      },
      {
        root: Asked("Grow"),
        nodes: [
          node("Grow", Asked),
          node("Leaf", Born, from=by(0, "grows")),
          node("Leaf", Enters(column="state", state="In"), from=by(0, "grows")),
        ],
        rows: [
          lock("User", Layer(0), Share, Caller),
          lock("Branch", Item("branch"), Change, Host),
          lock("Branch", Item("other"), Change, Total),
          lock("Tree", Along(line=1, up), Change, TotalUp),
          lock("Tree", Along(line=2, up), Change, TotalUp),
        ],
        keys: [],
      },
      {
        root: Asked("Cut"),
        nodes: [
          node("Cut", Asked),
          node("Branch", Removed, from=by(0, "cuts")),
          node("Leaf", Removed, from=by(0, "cuts")),
        ],
        rows: [
          lock("User", Layer(0), Share, Caller),
          lock("Branch", Item("branch"), Strong, Host),
          lock("Leaf", Within(line=1, "branch"), Strong, RemovedToo),
          lock("Branch", Along(line=2, hop("other", "Branch")), Change, Total),
          lock("Tree", Along(line=1, up), Change, Total),
          lock("Tree", Along(line=3, up), Change, TotalUp),
        ],
        keys: [],
      },
    ],
    fingerprint: "trees",
  }
}

///|
fn whole_of(cells : @plan.Cells, name : String) -> Int64 {
  match cells.get(name) {
    Some(Int(n)) => n
    _ => 0L
  }
}

///|
/// What does not stand there as it would be worked out from what is stored.
async fn otherwise_than_anew(bench : @trial.Bench) -> Array[String] {
  let leaves = bench.table("Leaf")
  let branches = bench.table("Branch")
  let out = []
  let told = (row : @plan.Stored, name : String, wanted : @plan.Value) => {
    if row.cells.get(name) != Some(wanted) {
      out.push(
        "\{row.key.id}.\{name} is \{@debug.to_string(row.cells.get(name))}, and not \{@debug.to_string(wanted)}",
      )
    }
  }
  let sum = (rows : Array[@plan.Stored], name : String) => {
    rows.fold(init=0L, (a, r) => a + whole_of(r.cells, name))
  }
  // The value of the row that comes last by `at`, or first.
  let end = (rows : Array[@plan.Stored], name : String, last : Bool) => {
    let rows = rows.copy()
    rows.sort_by((a, b) => {
      whole_of(a.cells, "at").compare(whole_of(b.cells, "at"))
    })
    match (if last { rows.last() } else { rows.get(0) }) {
      Some(row) => @plan.Value::Int(whole_of(row.cells, name))
      None => Null
    }
  }
  for b in branches {
    let of = (column : String) => {
      leaves.filter(l => l.cells[column] == Text(b.key.id))
    }
    let all = of("branch")
    let there = all.filter(l => l.cells["state"] == Text("In"))
    told(b, "count", Int(there.length().to_int64()))
    told(b, "sum", Int(sum(there, "n")))
    told(b, "all", Int(sum(all, "n")))
    told(b, "last", end(there, "n", true))
    told(b, "first", end(there, "n", false))
    told(b, "named", Int(sum(of("other"), "n")))
  }
  for t in bench.table("Tree") {
    let on = branches.filter(b => b.cells["tree"] == Text(t.key.id))
    told(t, "sum", Int(sum(on, "sum")))
    told(
      t,
      "full",
      Int(on.filter(b => whole_of(b.cells, "sum") > 10L).length().to_int64()),
    )
    told(t, "newest", end(on, "sum", true))
    told(t, "oldest", end(on, "sum", false))
  }
  out
}

///|
async fn on_trees(name : String, f : async (@trial.Bench) -> Unit) -> Unit {
  @trial.on_both("trees_\{name}", trees, Map([]), async fn(bench) {
    plainly(async fn() {
      bench.seed([people[0]])
      for t in ["t1", "t2"] {
        bench.seed([("Tree", t, Map([]))])
      }
      for i, b in [("b1", "t1"), ("b2", "t1"), ("b3", "t2"), ("b4", "t2")] {
        bench.seed([
          ("Branch", b.0, Map([("tree", Text(b.1)), ("at", Int(i.to_int64()))])),
        ])
      }
      f(bench)
    })
  })
}

///|
fn growing(
  branch : String,
  other : String,
  n : Int64,
  at : Int64,
) -> @run.Cause {
  asks_for("Grow", [
    ("branch", Text(branch)),
    ("other", Text(other)),
    ("n", Int(n)),
    ("at", Int(at)),
  ])
}

///|
fn turning(leaf : String, what : Int64, n : Int64) -> @run.Cause {
  asks_for("Turn", [("leaf", Text(leaf)), ("what", Int(what)), ("n", Int(n))])
}

///|
async test "after any dispatch, all that is computed stands there as if it were worked out anew" {
  on_trees("random", async fn(bench) {
    let mut seed = 20261225L
    let any = (n : Int32) => {
      seed = (seed * 1103515245L + 12345L) & 0x7fffffffL
      ((seed >> 8) % n.to_int64()).to_int()
    }
    let done : Map[String, Int32] = Map([])
    for i in 0..<120 {
      let names = ["b1", "b2", "b3", "b4"]
      let leaves = bench.table("Leaf")
      let (what, ask) = if leaves.length() < 3 || any(3) == 0 {
        // Later ones may come earlier by `at`, and no two are the same.
        let at = any(1000).to_int64() * 1000L + i.to_int64()
        (
          "grow",
          growing(names[any(4)], names[any(4)], any(21).to_int64() - 5L, at),
        )
      } else {
        let leaf = leaves[any(leaves.length())].key.id
        let what = [0, 1, 1, 2, 2, 2, 3][any(7)]
        (
          "turn \{what}",
          turning(leaf, what.to_int64(), any(21).to_int64() - 5L),
        )
      }
      let how = end_of(bench.engine, ask)
      if how == "done" {
        done[what] = done.get(what).unwrap_or(0) + 1
      } else if how != "there_already" {
        fail("\{i}, \{what}: \{how}")
      }
      let wrong = otherwise_than_anew(bench)
      if wrong != [] {
        fail("\{i}, \{what}: \{wrong.join("; ")}")
      }
    }
    // Each kind of change has been made, and more than once.
    for what in ["grow", "turn 0", "turn 1", "turn 2", "turn 3"] {
      if done.get(what).unwrap_or(0) < 3 {
        fail(
          "\{what} has not been made often enough: \{@debug.to_string(done)}",
        )
      }
    }
  })
}

///|
async test "the rows that go with another are taken off everywhere, and one named otherwise keeps it there" {
  on_trees("cut", async fn(bench) {
    let engine = bench.engine
    for i, one in [("b1", "b3", 5L), ("b1", "b1", 7L), ("b2", "b3", 20L)] {
      assert_eq(
        end_of(engine, growing(one.0, one.1, one.2, i.to_int64())),
        "done",
      )
    }
    let had = whole(engine)
    // Two leaves name it, and they do not go with it.
    assert_eq(
      end_of(engine, asks_for("Cut", [("branch", Text("b3"))])),
      "still_referenced",
    )
    assert_eq(whole(engine), had)
    // The leaves on it go with it, also the one that names it as well.
    assert_eq(end_of(engine, asks_for("Cut", [("branch", Text("b1"))])), "done")
    assert_eq(ids(bench.table("Branch")), ["b2", "b3", "b4"])
    assert_eq(bench.table("Leaf").length(), 1)
    assert_eq(otherwise_than_anew(bench), [])
  })
}

///|
async test "a sum is exact where a floating point number is not, and no sum goes round" {
  on_trees("exact", async fn(bench) {
    let engine = bench.engine
    let sums = async fn() {
      let on = bench.table("Branch").map(b => whole_of(b.cells, "sum"))
      (on[0], on[1])
    }
    assert_eq(
      end_of(engine, growing("b1", "b2", 9007199254740993L, 1L)),
      "done",
    )
    assert_eq(end_of(engine, growing("b1", "b2", 1L, 2L)), "done")
    assert_eq(sums(), (9007199254740994L, 0L))
    assert_eq(otherwise_than_anew(bench), [])
    let most = 9223372036854775807L
    assert_eq(
      end_of(engine, growing("b1", "b2", most - 9007199254740994L, 3L)),
      "done",
    )
    assert_eq(sums(), (most, 0L))
    assert_eq(otherwise_than_anew(bench), [])
    let had = whole(engine)
    let how = end_of(engine, growing("b1", "b3", 1L, 4L))
    assert_eq(how, "broken: Branch.sum has grown too large")
    assert_eq(whole(engine), had)
  })
}

///|
/// A leaf with a number of its own choosing, for the rows that go together go by it.
fn leaf_of(
  id : String,
  branch : String,
  n : Int64,
  at : Int64,
) -> (String, String, @plan.Cells) {
  let cells : @plan.Cells = Map([
    ("branch", Text(branch)),
    ("other", Text("b3")),
    ("n", Int(n)),
    ("at", Int(at)),
    ("state", Text("In")),
  ])
  ("Leaf", id, cells)
}

///|
async test "a sum that has no room on the way is an error, also where it would have had room in the end" {
  // The tree has room for five more. Cut takes both of the first two, in this order.
  let most = 9223372036854775802L
  for
    name, one in {
      "down": (10L, -10L, "done"),
      "up": (-10L, 10L, "broken: Tree.sum has grown too large"),
    } {
    on_trees("way_\{name}", async fn(bench) {
      let engine = bench.engine
      bench.seed([leaf_of("l1", "b1", one.0, 1L)])
      bench.seed([leaf_of("l2", "b1", one.1, 2L)])
      bench.seed([leaf_of("l3", "b2", most, 3L)])
      assert_eq(otherwise_than_anew(bench), [])
      let had = whole(engine)
      assert_eq(
        end_of(engine, asks_for("Cut", [("branch", Text("b1"))])),
        one.2,
      )
      assert_eq(otherwise_than_anew(bench), [])
      assert_eq(whole(engine) == had, one.2 != "done")
    })
  }
}
