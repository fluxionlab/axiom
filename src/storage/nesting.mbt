// The limits for what is nested in a query. How long an `And` or an `Or` is does not count, see
// `MatchExp::terms`.

///|
/// How many relations a query may go into one another for.
const MAX_NESTED_RELATIONS = 32

///|
/// Whether more than `@core.MAX_NESTED_CONDITIONS` are nested in `self`.
pub fn MatchExp::is_nested_too_deep(self : MatchExp) -> Bool {
  match_exp_is_deeper(self, @core.MAX_NESTED_CONDITIONS)
}

///|
fn match_exp_is_deeper(exp : MatchExp, limit : Int32) -> Bool {
  match exp {
    And(_, _) | Or(_, _) =>
      limit == 0 ||
      exp.terms().any(term => match_exp_is_deeper(term, limit - 1))
    Not(inner)
    | RelationMatch(_, inner)
    | Exists(filter=inner, ..)
    | NotExists(filter=inner, ..) =>
      limit == 0 || match_exp_is_deeper(inner, limit - 1)
    RelationLinkMatch(_, of_link, of_target) =>
      limit == 0 ||
      match_exp_is_deeper(of_link, limit - 1) ||
      match_exp_is_deeper(of_target, limit - 1)
    All
    | Eq(_, _)
    | Ne(_, _)
    | Gt(_, _)
    | Gte(_, _)
    | Lt(_, _)
    | Lte(_, _)
    | IsNull(_)
    | IsNotNull(_)
    | In(_, _)
    | NotIn(_, _)
    | Like(_, _)
    | NotLike(_, _)
    | Contains(_, _)
    | StartsWith(_, _)
    | EndsWith(_, _)
    | Between(_, _, _)
    | FieldRef(_, _, _)
    | HierarchyMatch(..)
    | CustomOp(_, _, _) => false
  }
}

///|
fn having_exp_is_deeper(exp : HavingExp, limit : Int32) -> Bool {
  match exp {
    And(_, _) | Or(_, _) =>
      limit == 0 ||
      @joined.terms(exp, exp.sides()).any(term => {
        having_exp_is_deeper(term, limit - 1)
      })
    Not(inner) => limit == 0 || having_exp_is_deeper(inner, limit - 1)
    Eq(_, _)
    | Ne(_, _)
    | Gt(_, _)
    | Gte(_, _)
    | Lt(_, _)
    | Lte(_, _)
    | IsNull(_)
    | IsNotNull(_) => false
  }
}
