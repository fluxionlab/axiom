///|
priv enum Tree {
  Leaf(Int32)
  Both(Tree, Tree)
  Other(Tree, Tree)
}

///|
fn sides(tree : Tree) -> (Tree, Tree)? {
  match tree {
    Both(left, right) => Some((left, right))
    Leaf(_) | Other(_, _) => None
  }
}

///|
fn name(tree : Tree) -> String {
  match tree {
    Leaf(n) => n.to_string()
    Other(_, _) => "other"
    Both(_, _) => "both"
  }
}

///|
/// `0..<count`, each joined to what is before it (`leftward`), or to what is after it.
fn list(count : Int32, leftward : Bool) -> Tree {
  if leftward {
    let mut tree = Leaf(0)
    for i in 1..<count {
      tree = Both(tree, Leaf(i))
    }
    tree
  } else {
    let mut tree = Leaf(count - 1)
    for i = count - 2; i >= 0; i = i - 1 {
      tree = Both(Leaf(i), tree)
    }
    tree
  }
}

///|
fn parts(left : Tree, right : Tree) -> Array[(Tree, Tree)]? {
  match (left, right) {
    (Leaf(a), Leaf(b)) if a == b => Some([])
    (Both(a, b), Both(c, d)) | (Other(a, b), Other(c, d)) =>
      Some([(b, d), (a, c)])
    _ => None
  }
}

///|
/// How many joins are above the deepest term. Not by calling itself.
fn depth(tree : Tree) -> Int32 {
  let open = [(tree, 0)]
  let mut deepest = 0
  while open.pop() is Some((at, level)) {
    if level > deepest {
      deepest = level
    }
    if at is Both(left, right) {
      open.push((left, level + 1))
      open.push((right, level + 1))
    }
  }
  deepest
}

///|
test "joined: the terms are in their order, and what is joined otherwise is one term" {
  let tree = Both(
    Both(Leaf(1), Other(Leaf(2), Leaf(3))),
    Both(Leaf(4), Both(Leaf(5), Leaf(6))),
  )
  debug_inspect(
    @joined.terms(tree, sides).map(name),
    content=(
      #|["1", "other", "4", "5", "6"]
    ),
  )
  inspect(
    @joined.fold(tree, sides, name, (a, b) => "(\{a} \{b})"),
    content="((1 other) (4 (5 6)))",
  )
  inspect(@joined.terms(Leaf(7), sides).length(), content="1")
  inspect(@joined.fold(Leaf(7), sides, name, (a, b) => a + b), content="7")
}

///|
test "joined: what a term raises is raised" {
  let walked = []
  let raised = try
    @joined.fold(
      list(5, true),
      sides,
      term => {
        walked.push(name(term))
        if term is Leaf(2) {
          fail("two")
        }
      },
      (_, _) => (),
    )
  catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(raised)
  debug_inspect(
    walked,
    content=(
      #|["0", "1", "2"]
    ),
  )
}

///|
test "joined: a tree of 64 levels is left as it is, and a deeper one is put together by halves" {
  for leftward in [true, false] {
    for count in [1, 2, 65] {
      let tree = list(count, leftward)
      assert_true(
        physical_equal(@joined.leveled(tree, sides, (a, b) => Both(a, b)), tree),
      )
    }
    for count in [66, 1000, 100000] {
      let made = @joined.leveled(list(count, leftward), sides, (a, b) => {
        Both(a, b)
      })
      assert_true(depth(made) <= 17)
      let terms = @joined.terms(made, sides)
      assert_eq(terms.length(), count)
      for i, term in terms {
        guard term is Leaf(n) && n == i else { fail("term \{i} of \{count}") }
      }
    }
  }
}

///|
test "joined: a million terms are walked, compared and let go of" {
  for leftward in [true, false] {
    let count = 1000000
    let tree = list(count, leftward)
    assert_eq(@joined.terms(tree, sides).length(), count)
    assert_eq(@joined.fold(tree, sides, _ => 1, (a, b) => a + b), count)
    assert_true(@joined.same(tree, list(count, leftward), parts))
    assert_false(@joined.same(tree, list(count - 1, leftward), parts))
    assert_false(@joined.same(tree, list(count, !leftward), parts))
  }
}
