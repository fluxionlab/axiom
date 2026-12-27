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
    by: Refers("board"),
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
  {
    "board": board,
    "room": Int(1L),
    "amount": amount,
    "at": at,
    "shown": Bool(shown),
  }
}

///|
/// What the column of one host has, the way the dispatch keeps it.
priv struct Kept {
  mut sum : Int64
  mut picked : (@plan.Value, @plan.Value, String)?
}

///|
/// Whether a row counts for the host, written down once more and in another way. `alike`: the hosts are those of the
/// first room, and others may have the same name.
fn counts(cells : @plan.Cells, host : String, alike : Bool) -> Bool {
  cells["board"] == Text(host) &&
  cells["shown"] == Bool(true) &&
  (!alike || cells["room"] == Int(1L))
}

///|
/// The boards of the first room go by their name alone.
fn by_name(key : @plan.Cells) -> String {
  match (key["name"], key["in"]) {
    (Text(name), Int(1L)) => name
    (Text(name), Int(n)) => "\{name} in \{n}"
    _ => abort("nothing is called so")
  }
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
  for one in formulas.map(f => [(f, false), (f, true)]).flatten() {
    let (formula, alike) = one
    let plan = if alike {
      { ..derived(formula), by: Alike([("board", "name"), ("room", "in")]), }
    } else {
      derived(formula)
    }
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
        let cells = a_row(
          match random(5) {
            0 => if alike && random(2) == 0 { Text("b3") } else { Null }
            1 | 2 => Text("b1")
            _ => Text("b2")
          },
          some(Int(random(9).to_int64() - 4L)),
          some(Int(random(4).to_int64())),
          shown=random(4) != 0,
        )
        if alike {
          cells["room"] = match random(6) {
            0 => Null
            1 => Int(2L)
            _ => Int(1L)
          }
        }
        Some(cells)
      }
      match now {
        Some(cells) => rows[id] = cells
        None => rows.remove(id)
      }
      let moves = touched(
        plan,
        ty=Int,
        { entity: "Post", id, },
        was=seen(was),
        now=seen(now),
        named=key => by_name(key),
        host => columns.get(host).bind(c => c.picked).map(p => (p.1, p.2)),
      )
      assert_true(moves.length() <= 2)
      for t in moves {
        assert_eq((t.host.entity, t.column), ("Board", "c"))
        // Nobody has that key.
        guard columns.get(t.host.id) is Some(column) else {
          assert_true(alike)
          continue
        }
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
              .filter(r => {
                r.1["board"] == Text(t.host.id) &&
                (!alike || r.1["room"] == Int(1L))
              })
              .map(r => (r.0, Row(r.1) as &@eval.View))
            column.picked = match pick(plan, ty=Int, all) {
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
        let mine = rows.to_array().filter(r => counts(r.1, h, alike))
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
      ty=Int,
      { entity: "Post", id: "p", },
      was=seen(Some(a_row(Text("b1"), Int(was), Null))),
      now=seen(Some(a_row(Text("b1"), Int(now), Null))),
      named=key => by_name(key),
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
  assert_eq(
    said,
    "\{plan.entity}.\{plan.column}: the result is beyond the largest number that can be kept",
  )
}

///|
test "what is added up is told in the parts of the column" {
  let amount : @plan.Ast = Cell(Line, {
    from: "Post",
    hops: [],
    column: "amount",
    ty: Decimal(9, 2),
  })
  let row = (n : Int64) => seen(Some(a_row(Text("b1"), Int(n), Int(1L))))
  let told = (formula : @plan.FormulaPlan, ty : @plan.TypePlan, n : Int64) => {
    touched(
      derived(formula),
      ty~,
      { entity: "Post", id: "p", },
      was=None,
      now=row(n),
      named=key => by_name(key),
      _ => None,
    ).map(t => t.becomes) catch {
      Wrong(_) => []
      err => raise err
    }
  }
  // 1.50 is 150 hundredths, 15000 of a column with four places, and 15 of one with one.
  assert_eq(told(Sum(amount), Decimal(18, 2), 150L), [Add(Int(150L))])
  assert_eq(told(Sum(amount), Decimal(18, 4), 150L), [Add(Int(15000L))])
  assert_eq(told(Sum(amount), Decimal(18, 1), 150L), [Add(Int(15L))])
  assert_eq(told(Sum(amount), Decimal(18, 1), 155L), [])
  let last : @plan.FormulaPlan = Latest(value=amount, by=cell("at"))
  assert_eq(told(last, Opt(Decimal(18, 4)), 150L), [
    Put(value=Int(15000L), by=Int(1L), from="p"),
  ])
  let rows : Array[(String, &@eval.View)] = [
    ("p", Row(a_row(Text("b1"), Int(150L), Int(1L)))),
  ]
  assert_eq(
    pick(derived(last), ty=Opt(Decimal(18, 4)), rows),
    Some((Int(15000L), "p")),
  )
}

///|
/// Three layers: the parts of a post, the posts of a board, and the board. A post belongs to one
/// board and may be shown on another; it counts while it is open and has parts enough. So its column
/// that is computed is what is added up above it, and is in the condition, too.
test "a sum of sums, by either of two references, while the state of the row lets it count" {
  let mut state = 2463534242UL
  let random = (below : Int32) => {
    state = state ^ (state << 13)
    state = state ^ (state >> 7)
    state = state ^ (state << 17)
    (state % below.to_uint64()).to_int()
  }
  let of_post = (column : String, ty : @plan.TypePlan) => {
    @plan.Ast::Cell(Line, { from: "Post", hops: [], column, ty, })
  }
  let weight : @plan.DerivedPlan = {
    entity: "Post",
    column: "weight",
    formula: Sum(Cell(Line, { from: "Part", hops: [], column: "n", ty: Int, })),
    source: "Part",
    by: Refers("post"),
    where_: Lit(Bool(true)),
  }
  let counts_now : @plan.Ast = Apply(And, [
    Apply(Equal, [
      of_post("state", OneOf(["draft", "open", "shut"])),
      Lit(Choice("open")),
    ]),
    Apply(AtMost, [Lit(Int(3L)), of_post("weight", Int)]),
  ])
  let above = (column : String, by : String) => {
    let plan : @plan.DerivedPlan = {
      entity: "Board",
      column,
      formula: Sum(of_post("weight", Int)),
      source: "Post",
      by: Refers(by),
      where_: counts_now,
    }
    plan
  }
  let on_board = [above("own", "board"), above("shown", "beside")]
  let boards = ["b1", "b2"]
  let posts : Map[String, @plan.Cells] = Map([])
  let parts : Map[String, @plan.Cells] = Map([])
  let kept : Map[(String, String), Int64] = Map([])
  let mut moved = 0
  let mut gone = 0
  // What the dispatch does: a change goes up one layer, and from there on up.
  let post_changes = (id : String, was : @plan.Cells?, now : @plan.Cells?) => {
    match now {
      Some(cells) => posts[id] = cells
      None => posts.remove(id)
    }
    for plan in on_board {
      for
        t in touched(
          plan,
          ty=Int,
          { entity: "Post", id, },
          was=seen(was),
          now=seen(now),
          named=key => by_name(key),
          _ => None,
        ) {
        guard t.becomes is Add(Int(n)) else { fail("not a number") }
        let at = (t.host.id, t.column)
        kept[at] = kept.get_or_default(at, 0L) + n
        moved += 1
      }
    }
  }
  let board = () => {
    match random(3) {
      0 => @plan.Value::Null
      n => Text("b\{n}")
    }
  }
  for _ in 0..<6000 {
    if random(3) == 0 {
      let id = "p\{random(4)}"
      match posts.get(id) {
        None =>
          post_changes(
            id,
            None,
            Some({
              "board": board(),
              "beside": board(),
              "state": Text("draft"),
              "weight": Int(0L),
            }),
          )
        // It goes, and its parts with it: what they come to is taken from both boards at once.
        Some(was) if random(6) == 0 => {
          for part in parts.to_array() {
            if part.1["post"] == Text(id) {
              parts.remove(part.0)
            }
          }
          if was["board"] is Text(_) &&
            was["beside"] is Text(_) &&
            was["state"] == Text("open") &&
            was["weight"] is Int(3L..<_) {
            gone += 1
          }
          post_changes(id, Some(was), None)
        }
        Some(was) => {
          let now = was.copy()
          match random(3) {
            0 => now["board"] = board()
            1 => now["beside"] = board()
            _ => now["state"] = Text(["draft", "open", "shut"][random(3)])
          }
          post_changes(id, Some(was), Some(now))
        }
      }
    } else {
      let id = "n\{random(8)}"
      let was = parts.get(id)
      let there = posts.keys().collect()
      let now : @plan.Cells? = if there.is_empty() ||
        (was is Some(_) && random(4) == 0) {
        None
      } else {
        Some({
          "post": Text(there[random(there.length())]),
          "n": Int(random(5).to_int64()),
        })
      }
      match now {
        Some(cells) => parts[id] = cells
        None => parts.remove(id)
      }
      for
        t in touched(
          weight,
          ty=Int,
          { entity: "Part", id, },
          was=seen(was),
          now=seen(now),
          named=key => by_name(key),
          _ => None,
        ) {
        guard t.becomes is Add(Int(n)) &&
          posts.get(t.host.id) is Some(was) &&
          was["weight"] is Int(old) else {
          fail("no post")
        }
        let now = was.copy()
        now["weight"] = Int(old + n)
        post_changes(t.host.id, Some(was), Some(now))
      }
    }
    // All of it once more, from the parts alone.
    let weights : Map[String, Int64] = Map([])
    for _, part in parts {
      guard part["post"] is Text(post) && part["n"] is Int(n) else { fail("") }
      weights[post] = weights.get_or_default(post, 0L) + n
    }
    for id, post in posts {
      assert_eq(post["weight"], Int(weights.get_or_default(id, 0L)))
    }
    for b in boards {
      for one in [("own", "board"), ("shown", "beside")] {
        let mut sum = 0L
        for id, post in posts {
          let w = weights.get_or_default(id, 0L)
          if post[one.1] == Text(b) && post["state"] == Text("open") && w >= 3L {
            sum += w
          }
        }
        assert_eq(kept.get_or_default((b, one.0), 0L), sum)
      }
    }
  }
  assert_true(moved > 1000)
  assert_true(gone > 10)
}

///|
/// Which host it can be taken for, where it stands there and what is taken from it, written down once more.
fn stands(cells : @plan.Cells?) -> (String, @plan.Value, @plan.Value)? {
  guard cells is Some(cells) &&
    cells["shown"] == Bool(true) &&
    cells["board"] is Text(host) &&
    cells["at"] is Int(_) else {
    return None
  }
  Some((host, cells["at"], cells["amount"]))
}

///|
test "the last of a host is another only where a row that counts for it comes, goes, or is another in it" {
  let rows : Array[@plan.Cells?] = [None]
  for board in [@plan.Value::Text("b1"), Text("b2"), Null] {
    for amount in [@plan.Value::Int(1), Int(2)] {
      for at in [@plan.Value::Int(1), Int(2), Null] {
        for shown in [true, false] {
          rows.push(Some(a_row(board, amount, at, shown~)))
        }
      }
    }
  }
  let named : (@plan.Cells) -> String raise @eval.Short = key => {
    match key.get("name") {
      Some(Text(board)) => board
      _ => abort("a key without a value")
    }
  }
  let mut none = 0
  for
    formula in [
      @plan.FormulaPlan::Latest(value=cell("amount"), by=cell("at")),
      Earliest(value=cell("amount"), by=cell("at")),
    ] {
    // Told by a reference, or by what the two have in common.
    for by in [@plan.GroupPlan::Refers("board"), Alike([("board", "name")])] {
      let plan = { ..derived(formula), by, }
      for was in rows {
        for now in rows {
          let told = lines_moved(
            plan,
            ty=Int,
            was=seen(was),
            now=seen(now),
            named~,
          )
          let (before, after) = (stands(was), stands(now))
          let by_hand = []
          if before != after {
            for one in [before, after] {
              if one is Some((host, _, _)) && !by_hand.contains(host) {
                by_hand.push(host)
              }
            }
          }
          assert_eq(told, by_hand)
          if told is [] {
            none += 1
          }
        }
      }
    }
  }
  // Eight that count, each with itself; and all that count nowhere, with each other.
  assert_eq(none, 4 * (8 + 29 * 29))
}

///|
test "whose last is another is not told where something of the row is not read" {
  let far : @plan.Ast = Cell(Line, {
    from: "Post",
    hops: [{ via: "board", to: "Board", maybe: false, now: false, }],
    column: "open",
    ty: Bool,
  })
  let plan = {
    ..derived(Latest(value=cell("amount"), by=cell("at"))),
    where_: far,
  }
  let row = seen(Some(a_row(Text("b1"), Int(1), Int(1))))
  let said = try
    lines_moved(plan, ty=Int, was=row, now=row, named=_ => "")
  catch {
    NotRead(_, [hop, ..]) => "not read: \{hop.via}"
    _ => "something else"
  } noraise {
    told => told.join(", ")
  }
  assert_eq(said, "not read: board")
}

///|
test "a row of which it cannot be told what is taken from it may be another for all it points at" {
  let plan = derived(
    Latest(
      value=Apply(Add, [cell("amount"), Lit(Int(9_223_372_036_854_775_807L))]),
      by=cell("at"),
    ),
  )
  let told_by = (plan, was : @plan.Cells, now : @plan.Cells) => {
    lines_moved(plan, ty=Int, was=seen(Some(was)), now=seen(Some(now)), named=_ => {
      ""
    })
  }
  let told = (was, now) => told_by(plan, was, now)
  let fits = a_row(Text("b1"), Int(0), Int(1))
  let large = a_row(Text("b1"), Int(1), Int(1))
  let aside = a_row(Text("b2"), Int(1), Int(1), shown=false)
  assert_eq(told(fits, fits), [])
  assert_eq(told(large, large), ["b1"])
  // Of one that does not count nothing is worked out.
  assert_eq(told(aside, aside), [])
  assert_eq(told(large, aside), ["b1"])
  // Nor can it be told whether it counts.
  let plan = {
    ..plan,
    where_: Apply(Less, [
      Lit(Int(0L)),
      Apply(Add, [cell("amount"), Lit(Int(9_223_372_036_854_775_807L))]),
    ]),
  }
  assert_eq(told_by(plan, fits, large), ["b1"])
  assert_eq(told_by(plan, large, aside), ["b1", "b2"])
}
