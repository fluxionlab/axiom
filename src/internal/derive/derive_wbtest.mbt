///|
/// A source row by itself.
priv struct Row(@plan.Cells)

///|
impl @eval.View for Row with fn cell(self, row, path) {
  guard row is Line && path.hops is [] else { raise NotRead(row, path.hops) }
  self.0[path.column]
}

///|
impl @eval.View for Row with fn id(_self, row) {
  raise NotRead(row, [])
}

///|
impl @eval.View for Row with fn my_id(_self) {
  raise Wrong("")
}

///|
impl @eval.View for Row with fn mine(_self, _) {
  raise Wrong("")
}

///|
impl @eval.View for Row with fn claim(_self, _) {
  raise Wrong("")
}

///|
impl @eval.View for Row with fn is_live(_self, _, _) {
  raise Wrong("")
}

///|
impl @eval.View for Row with fn now(_self) {
  raise Wrong("")
}

///|
impl @eval.View for Row with fn digest(_self, _, _) {
  raise Wrong("")
}

///|
impl @eval.View for Row with fn received(_self) {
  raise Wrong("")
}

///|
impl @eval.View for Row with fn setting(_self, _) {
  raise Wrong("")
}

///|
impl @eval.View for Row with fn answer(_self, _) {
  raise Wrong("")
}

///|
impl @eval.View for Row with fn newborn(_self, _) {
  raise Wrong("")
}

///|
impl @eval.View for Row with fn how_many(_self, _) {
  raise Wrong("")
}

///|
fn cell(column : String) -> @plan.Ast {
  Cell(Line, { from: "Post", hops: [], column, ty: Int, })
}

///|
fn derived(formula : @plan.FormulaPlan) -> @plan.DerivedPlan {
  {
    entity: "Board",
    column: "c",
    formula,
    source: "Post",
    by: "board",
    where_: cell("shown"),
  }
}

///|
fn seen(cells : @plan.Cells?) -> &@eval.View? {
  match cells {
    Some(cells) => Some(Row(cells) as &@eval.View)
    None => None
  }
}

///|
fn a_row(
  board : @plan.Value,
  amount : @plan.Value,
  at : @plan.Value,
  shown~ : Bool = true,
) -> @plan.Cells {
  { "board": board, "amount": amount, "at": at, "shown": Bool(shown) }
}

///|
/// What the column of one host has, the way the dispatch keeps it.
priv struct Kept {
  mut sum : Int64
  mut picked : (@plan.Value, @plan.Value, String)?
}

///|
/// Whether a row counts for the host, written down once more and in another way.
fn counts(cells : @plan.Cells, host : String) -> Bool {
  cells["board"] == Text(host) && cells["shown"] == Bool(true)
}

///|
test "after every change the column is what it comes to from all the rows" {
  let mut state = 88172645463325252UL
  let random = (below : Int32) => {
    state = state ^ (state << 13)
    state = state ^ (state >> 7)
    state = state ^ (state << 17)
    (state % below.to_uint64()).to_int()
  }
  let hosts = ["b1", "b2"]
  let formulas : Array[@plan.FormulaPlan] = [
    Count,
    Sum(cell("amount")),
    Latest(value=cell("amount"), by=cell("at")),
    Earliest(value=cell("amount"), by=cell("at")),
  ]
  let seen_moves : Map[String, Int32] = Map([])
  for formula in formulas {
    let plan = derived(formula)
    let rows : Map[String, @plan.Cells] = Map([])
    let columns : Map[String, Kept] = Map([])
    for h in hosts {
      columns[h] = { sum: 0L, picked: None, }
    }
    for _ in 0..<4000 {
      let id = "p\{random(6)}"
      let was = rows.get(id)
      let now = if was is Some(_) && random(4) == 0 {
        None
      } else {
        let some = (v : @plan.Value) => {
          match random(9) {
            0 => @plan.Value::Null
            1 => Gone
            _ => v
          }
        }
        Some(
          a_row(
            match random(5) {
              0 => Null
              1 | 2 => Text("b1")
              _ => Text("b2")
            },
            some(Int(random(9).to_int64() - 4L)),
            some(Int(random(4).to_int64())),
            shown=random(4) != 0,
          ),
        )
      }
      match now {
        Some(cells) => rows[id] = cells
        None => rows.remove(id)
      }
      let moves = touched(
        plan,
        { entity: "Post", id, },
        was=seen(was),
        now=seen(now),
        host => columns[host].picked.map(p => (p.1, p.2)),
      )
      assert_true(moves.length() <= 2)
      for t in moves {
        assert_eq((t.host.entity, t.column), ("Board", "c"))
        let column = columns[t.host.id]
        let word = match t.becomes {
          Add(Int(n)) => {
            assert_true(n != 0L)
            column.sum += n
            "add"
          }
          Put(value~, by~, from~) => {
            assert_eq(from, id)
            assert_true(column.picked != Some((value, by, from)))
            column.picked = Some((value, by, from))
            "put"
          }
          Again => {
            let all = rows
              .to_array()
              .filter(r => r.1["board"] == Text(t.host.id))
              .map(r => (r.0, Row(r.1) as &@eval.View))
            column.picked = match pick(plan, all) {
              Some((value, id)) => Some((value, rows[id]["at"], id))
              None => None
            }
            "again"
          }
          _ => fail("not a number")
        }
        seen_moves[word] = seen_moves.get_or_default(word, 0) + 1
      }
      for h in hosts {
        let mine = rows.to_array().filter(r => counts(r.1, h))
        let mut sum = 0L
        for r in mine {
          sum += match (formula, r.1["amount"]) {
            (Count, _) => 1L
            (Sum(_), Int(n)) => n
            _ => 0L
          }
        }
        assert_eq(columns[h].sum, sum)
        // Six ids of one letter and one digit: their order is that of the digits.
        let order = mine.filter(r => r.1["at"] is Int(_))
        order.sort_by_key(r => {
          guard r.1["at"] is Int(n) else { abort("") }
          n * 10L + (r.0.code_unit_at(1).to_int() - 48).to_int64()
        })
        let first = match formula {
          Latest(..) => order.last()
          Earliest(..) => order.get(0)
          _ => None
        }
        assert_eq(
          columns[h].picked,
          first.map(r => (r.1["amount"], r.1["at"], r.0)),
        )
      }
    }
  }
  for word in ["add", "put", "again"] {
    assert_true(seen_moves.get_or_default(word, 0) > 100, msg=word)
  }
}

///|
test "a sum is exact, and what is too large is told" {
  let plan = derived(Sum(cell("amount")))
  let move_ = (was : Int64, now : Int64) => {
    touched(
      plan,
      { entity: "Post", id: "p", },
      was=seen(Some(a_row(Text("b1"), Int(was), Null))),
      now=seen(Some(a_row(Text("b1"), Int(now), Null))),
      _ => None,
    ).map(t => t.becomes)
  }
  assert_eq(move_(1L, 9007199254740994L), [Add(Int(9007199254740993L))])
  assert_eq(move_(5L, 5L), [])
  let said = try move_(-2L, 9223372036854775807L) catch {
    Wrong(why) => why
    _ => "else"
  } noraise {
    _ => "moved"
  }
  assert_eq(said, "the result is beyond the largest number that can be kept")
}

///|
test "a change of any other column touches nothing" {
  let column = (name : String) => @plan.ColumnPlan::{
    name,
    ty: Int,
    how: Fixed,
    owners: [],
    group: None,
  }
  let program : @plan.Program = {
    ..@plan.Program::empty(),
    entities: [
      {
        name: "Post",
        columns: ["board", "amount", "at", "shown", "title"].map(column),
      },
    ],
    derived: [
      derived(Count),
      {
        ..derived(Latest(value=cell("amount"), by=cell("at"))),
        source: "Other",
      },
    ],
  }
  assert_eq(watched(program, "Post"), ["board", "shown"])
  assert_eq(
    watched(
      {
        ..program,
        derived: [
          derived(Latest(value=cell("amount"), by=cell("at"))),
          derived(Sum(cell("amount"))),
        ],
      },
      "Post",
    ),
    ["board", "shown", "amount", "at"],
  )
  assert_eq(watched(program, "Board"), [])
}
