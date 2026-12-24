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
#derive(Eq, Debug)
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
      And(l, r) | Or(l, r) => {
        visit(l)
        visit(r)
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
