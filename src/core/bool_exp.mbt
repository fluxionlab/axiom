///|
/// Declarative predicate comparison operators for `BoolExp`.
#derive(Eq, Debug)
pub(all) enum MatchOp {
  Eq(Json)
  Ne(Json)
  Gt(Json)
  Gte(Json)
  Lt(Json)
  Lte(Json)
  In(Array[Json])
  NotIn(Array[Json])
  IsNull
  IsNotNull
  Contains(String)
  StartsWith(String)
  EndsWith(String)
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
}

///|
pub fn BoolExp::atom(key : String, op : MatchOp) -> BoolExp {
  BoolExp::Atom(MatchAtom::new(key, op))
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
pub fn BoolExp::all(exprs : Array[BoolExp]) -> BoolExp {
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
pub fn BoolExp::any(exprs : Array[BoolExp]) -> BoolExp {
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
    }
  }
  visit(self)
  out
}
