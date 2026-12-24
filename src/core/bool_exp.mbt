///|
/// Declarative predicate comparison operators for `BoolExp`.
#derive(Eq, Debug)
pub(all) enum MatchOp {
  Eq(JsonLiteral)
  Ne(JsonLiteral)
  Gt(JsonLiteral)
  Gte(JsonLiteral)
  Lt(JsonLiteral)
  Lte(JsonLiteral)
  In(ReadOnlyArray[JsonLiteral])
  NotIn(ReadOnlyArray[JsonLiteral])
  IsNull
  IsNotNull
  Contains(String)
  StartsWith(String)
  EndsWith(String)
}

///|
pub fn MatchOp::eq(value : Json) -> MatchOp {
  MatchOp::Eq(JsonLiteral::new(value))
}

///|
pub fn MatchOp::ne(value : Json) -> MatchOp {
  MatchOp::Ne(JsonLiteral::new(value))
}

///|
pub fn MatchOp::gt(value : Json) -> MatchOp {
  MatchOp::Gt(JsonLiteral::new(value))
}

///|
pub fn MatchOp::gte(value : Json) -> MatchOp {
  MatchOp::Gte(JsonLiteral::new(value))
}

///|
pub fn MatchOp::lt(value : Json) -> MatchOp {
  MatchOp::Lt(JsonLiteral::new(value))
}

///|
pub fn MatchOp::lte(value : Json) -> MatchOp {
  MatchOp::Lte(JsonLiteral::new(value))
}

///|
pub fn MatchOp::in_(values : ArrayView[Json]) -> MatchOp {
  MatchOp::In(ReadOnlyArray::from_iter(values.iter().map(JsonLiteral::new)))
}

///|
pub fn MatchOp::not_in(values : ArrayView[Json]) -> MatchOp {
  MatchOp::NotIn(ReadOnlyArray::from_iter(values.iter().map(JsonLiteral::new)))
}

///|
/// Single field predicate atom inside a `BoolExp`.
#derive(Eq, Debug)
pub(all) struct MatchAtom {
  key : String
  op : MatchOp
}

///|
pub fn MatchAtom::new(key : String, op : MatchOp) -> MatchAtom {
  { key, op, }
}

///|
/// Traversal direction for transitive self-referential hierarchy queries (`WITH RECURSIVE`).
#derive(Eq, Debug)
pub(all) enum HierarchyDirection {
  Descendants
  Ancestors
}

///|
/// Pure immutable boolean expression tree used by conditions, constraints,
/// filtered views, scoped sequences, and storage queries.
#derive(Debug)
pub(all) enum BoolExp {
  True
  False
  Atom(MatchAtom)
  And(BoolExp, BoolExp)
  Or(BoolExp, BoolExp)
  Not(BoolExp)
  FieldRef(lhs~ : String, op~ : ScalarCompareOp, rhs~ : String)
  HierarchyMatch(
    parent_key~ : String,
    root_id~ : JsonLiteral,
    direction~ : HierarchyDirection,
    include_self~ : Bool,
    max_depth~ : Int32,
  )
  Exists(
    target_entity~ : String,
    join_pairs~ : ReadOnlyArray[KeyEquiJoinPair],
    filter~ : BoolExp,
  )
  NotExists(
    target_entity~ : String,
    join_pairs~ : ReadOnlyArray[KeyEquiJoinPair],
    filter~ : BoolExp,
  )
}

///|
/// Lists of any length are compared, so not by going into both sides.
pub impl Eq for BoolExp with fn equal(self, other) {
  @joined.same(self, other, (left, right) => {
    match (left, right) {
      (True, True) => Some([])
      (False, False) => Some([])
      (Atom(a), Atom(b)) if a == b => Some([])
      (FieldRef(lhs=a, op=b, rhs=c), FieldRef(lhs=d, op=e, rhs=f)) if a == d &&
        b == e &&
        c == f => Some([])
      (
        HierarchyMatch(
          parent_key=a,
          root_id=b,
          direction=c,
          include_self=d,
          max_depth=e,
        ),
        HierarchyMatch(
          parent_key=f,
          root_id=g,
          direction=h,
          include_self=i,
          max_depth=j,
        ),
      ) if a == f && b == g && c == h && d == i && e == j => Some([])
      (And(a, b), And(c, d)) => Some([(b, d), (a, c)])
      (Or(a, b), Or(c, d)) => Some([(b, d), (a, c)])
      (Not(a), Not(b)) => Some([(a, b)])
      (
        Exists(target_entity=a, join_pairs=b, filter=c),
        Exists(target_entity=d, join_pairs=e, filter=f),
      ) if a == d && b == e => Some([(c, f)])
      (
        NotExists(target_entity=a, join_pairs=b, filter=c),
        NotExists(target_entity=d, join_pairs=e, filter=f),
      ) if a == d && b == e => Some([(c, f)])
      _ => None
    }
  })
}

///|
pub fn BoolExp::exists(
  target_entity~ : String,
  join_pairs~ : ArrayView[KeyEquiJoinPair],
  filter~ : BoolExp = BoolExp::True,
) -> BoolExp {
  BoolExp::Exists(
    target_entity~,
    join_pairs=ReadOnlyArray::from_array(join_pairs),
    filter~,
  )
}

///|
pub fn BoolExp::not_exists(
  target_entity~ : String,
  join_pairs~ : ArrayView[KeyEquiJoinPair],
  filter~ : BoolExp = BoolExp::True,
) -> BoolExp {
  BoolExp::NotExists(
    target_entity~,
    join_pairs=ReadOnlyArray::from_array(join_pairs),
    filter~,
  )
}

///|
pub fn BoolExp::hierarchy_match(
  parent_key~ : String,
  root_id~ : Json,
  direction~ : HierarchyDirection = HierarchyDirection::Descendants,
  include_self~ : Bool = true,
  max_depth~ : Int32 = 64,
) -> BoolExp {
  BoolExp::HierarchyMatch(
    parent_key~,
    root_id=JsonLiteral::new(root_id),
    direction~,
    include_self~,
    max_depth~,
  )
}

///|
pub fn BoolExp::atom(key : String, op : MatchOp) -> BoolExp {
  BoolExp::Atom(MatchAtom::new(key, op))
}

///|
pub fn BoolExp::field_ref(
  lhs : String,
  op : ScalarCompareOp,
  rhs : String,
) -> BoolExp {
  BoolExp::FieldRef(lhs~, op~, rhs~)
}

///|
pub fn BoolExp::and_(lhs : BoolExp, rhs : BoolExp) -> BoolExp {
  BoolExp::And(lhs, rhs)
}

///|
pub fn BoolExp::or_(lhs : BoolExp, rhs : BoolExp) -> BoolExp {
  BoolExp::Or(lhs, rhs)
}

///|
pub fn BoolExp::not_(inner : BoolExp) -> BoolExp {
  BoolExp::Not(inner)
}

///|
/// Combines a list of boolean expressions with logical conjunction (`True` for empty).
pub fn BoolExp::all(exprs : ArrayView[BoolExp]) -> BoolExp {
  if exprs.length() == 0 {
    return BoolExp::True
  }
  let mut acc = exprs[0]
  for i = 1; i < exprs.length(); i = i + 1 {
    acc = BoolExp::And(acc, exprs[i])
  }
  acc
}

///|
/// Combines a list of boolean expressions with logical disjunction (`False` for empty).
pub fn BoolExp::any(exprs : ArrayView[BoolExp]) -> BoolExp {
  if exprs.length() == 0 {
    return BoolExp::False
  }
  let mut acc = exprs[0]
  for i = 1; i < exprs.length(); i = i + 1 {
    acc = BoolExp::Or(acc, exprs[i])
  }
  acc
}

///|
/// Returns all property/path keys referenced by atoms inside this `BoolExp`.
pub fn BoolExp::referenced_keys(self : BoolExp) -> Array[String] {
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  fn visit(node : BoolExp) -> Unit {
    match node {
      True | False => ()
      Atom(a) =>
        if !seen.contains(a.key) {
          seen[a.key] = true
          out.push(a.key)
        }
      And(_, _) | Or(_, _) =>
        for term in node.terms() {
          visit(term)
        }
      Not(inner) => visit(inner)
      FieldRef(lhs~, rhs~, ..) => {
        if !seen.contains(lhs) {
          seen[lhs] = true
          out.push(lhs)
        }
        if !seen.contains(rhs) {
          seen[rhs] = true
          out.push(rhs)
        }
      }
      HierarchyMatch(parent_key~, ..) =>
        if !seen.contains(parent_key) {
          seen[parent_key] = true
          out.push(parent_key)
        }
      Exists(join_pairs~, ..) | NotExists(join_pairs~, ..) =>
        for pair in join_pairs {
          if !seen.contains(pair.host_property) {
            seen[pair.host_property] = true
            out.push(pair.host_property)
          }
        }
    }
  }
  visit(self)
  out
}

///|
/// The two sides of what is joined as `self` is, by `And` or by `Or`.
fn BoolExp::sides(self : BoolExp) -> (BoolExp) -> (BoolExp, BoolExp)? {
  match self {
    And(_, _) =>
      exp => if exp is And(left, right) { Some((left, right)) } else { None }
    Or(_, _) =>
      exp => if exp is Or(left, right) { Some((left, right)) } else { None }
    _ => _ => None
  }
}

///|
/// The conditions that `self` joins by its `And` or its `Or`, from the first to the
/// last, however long they are: a walk goes over them instead of into both sides.
/// Of any other it is `self` alone.
pub fn BoolExp::terms(self : BoolExp) -> Array[BoolExp] {
  @joined.terms(self, self.sides())
}

///|
/// What `term` makes of each of `terms`, put together by `join` in the shape
/// `self` has.
pub fn[T] BoolExp::fold_terms(
  self : BoolExp,
  term : (BoolExp) -> T raise?,
  join : (T, T) -> T raise?,
) -> T raise? {
  @joined.fold(self, self.sides(), term, join)
}

///|
/// `self`, with `terms` put together by halves if they are more than a database
/// goes into. It means the same.
pub fn BoolExp::leveled(self : BoolExp) -> BoolExp {
  let join = if self is And(_, _) {
    (left, right) => BoolExp::And(left, right)
  } else {
    (left, right) => BoolExp::Or(left, right)
  }
  @joined.leveled(self, self.sides(), join)
}
