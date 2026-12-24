// Conditions are trees of two sides each: `a or b or c` is `Or(Or(a, b), c)`, so a list of a
// thousand is a thousand deep. Nothing here goes into a tree by calling itself, and a walk that
// goes over `terms` calls itself only for what is really nested.
//
// `sides` tells the two sides of a node that is joined as the first one is, and `None` for any other.

///|
/// How deep what is joined may be before `leveled` puts it together anew.
const MAX_LEVELS = 64

///|
priv enum Step[N] {
  Open(N)
  Join
}

///|
/// What `term` makes of each of the nodes that are joined, from the first to the last, put together
/// by `join` in the same shape.
pub fn[N, T] fold(
  node : N,
  sides : (N) -> (N, N)?,
  term : (N) -> T raise?,
  join : (T, T) -> T raise?,
) -> T raise? {
  let steps = [Open(node)]
  let made : Array[T] = []
  while steps.pop() is Some(step) {
    match step {
      Open(node) =>
        match sides(node) {
          Some((left, right)) => {
            steps.push(Join)
            steps.push(Open(right))
            steps.push(Open(left))
          }
          None => made.push(term(node))
        }
      Join => {
        let right = made.unsafe_pop()
        let left = made.unsafe_pop()
        made.push(join(left, right))
      }
    }
  }
  made.unsafe_pop()
}

///|
/// The nodes that are joined, from the first to the last.
pub fn[N] terms(node : N, sides : (N) -> (N, N)?) -> Array[N] {
  let out : Array[N] = []
  let open = [node]
  while open.pop() is Some(node) {
    match sides(node) {
      Some((left, right)) => {
        open.push(right)
        open.push(left)
      }
      None => out.push(node)
    }
  }
  out
}

///|
/// `items`, of which there is one at least, put together by halves.
pub fn[T] by_halves(items : ArrayView[T], join : (T, T) -> T) -> T {
  if items.length() == 1 {
    return items[0]
  }
  let half = items.length() / 2
  join(by_halves(items[:half], join), by_halves(items[half:], join))
}

///|
/// `node` as it is while it is no deeper than `MAX_LEVELS`, and else the same terms in the same order
/// put together by halves: a database goes into what it is sent by calling itself.
pub fn[N] leveled(node : N, sides : (N) -> (N, N)?, join : (N, N) -> N) -> N {
  let open = [(node, 0)]
  while open.pop() is Some((at, level)) {
    if sides(at) is Some((left, right)) {
      if level == MAX_LEVELS {
        return by_halves(terms(node, sides), join)
      }
      open.push((right, level + 1))
      open.push((left, level + 1))
    }
  }
  node
}

///|
/// Whether two nodes are the same all the way down. `parts` gives, of two that
/// are the same but for what is in them, what is to be compared of that, and
/// `None` of two that are not.
pub fn[N] same(left : N, right : N, parts : (N, N) -> Array[(N, N)]?) -> Bool {
  let open = [(left, right)]
  while open.pop() is Some((left, right)) {
    guard parts(left, right) is Some(inner) else { return false }
    open.append(inner)
  }
  true
}
