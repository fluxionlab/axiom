// What a read is asked for, copied when the read begins. The caller may go on changing the arrays
// it asked with while the statements of the read run: all of them answer the same question.

///|
/// A condition that shares no array with `self`, at any depth.
pub fn MatchExp::detached(self : MatchExp) -> MatchExp {
  match self {
    In(key, values) => In(key, values.copy())
    NotIn(key, values) => NotIn(key, values.copy())
    RelationMatch(relation, of_target) =>
      RelationMatch(relation, of_target.detached())
    RelationLinkMatch(relation, of_link, of_target) =>
      RelationLinkMatch(relation, of_link.detached(), of_target.detached())
    Exists(target_entity~, join_pairs~, filter~) =>
      Exists(
        target_entity~,
        join_pairs=join_pairs.copy(),
        filter=filter.detached(),
      )
    NotExists(target_entity~, join_pairs~, filter~) =>
      NotExists(
        target_entity~,
        join_pairs=join_pairs.copy(),
        filter=filter.detached(),
      )
    And(left, right) => And(left.detached(), right.detached())
    Or(left, right) => Or(left.detached(), right.detached())
    Not(inner) => Not(inner.detached())
    All
    | Eq(_, _)
    | Ne(_, _)
    | Gt(_, _)
    | Gte(_, _)
    | Lt(_, _)
    | Lte(_, _)
    | IsNull(_)
    | IsNotNull(_)
    | Like(_, _)
    | NotLike(_, _)
    | Contains(_, _)
    | StartsWith(_, _)
    | EndsWith(_, _)
    | Between(_, _, _)
    | FieldRef(_, _, _)
    | HierarchyMatch(..)
    | CustomOp(_, _, _) => self
  }
}

///|
fn OrderBy::detached(self : OrderBy) -> OrderBy {
  match self.expr {
    Property(_) => self
    Distance(property~, vector~, metric~) =>
      { ..self, expr: Distance(property~, vector=vector.copy(), metric~), }
  }
}

///|
fn Modifier::detached(self : Modifier) -> Modifier {
  { ..self, order_by: self.order_by.map(OrderBy::detached), }
}

///|
/// A query tree that shares no array with `self`, at any depth.
fn AttributeQuery::detached(self : AttributeQuery) -> AttributeQuery {
  match self {
    All => All
    Fields(fields) => Fields(fields.copy())
    Tree(fields~, relations~) =>
      Tree(
        fields=fields.copy(),
        relations=relations.map(relation => {
          property: relation.property,
          fields: relation.fields.copy(),
          match_exp: relation.match_exp.detached(),
          modifier: relation.modifier.map(Modifier::detached),
          sub_nodes: relation.sub_nodes.map(node => {
            property: node.property,
            fields: node.fields.copy(),
            match_exp: node.match_exp.detached(),
            modifier: node.modifier.map(Modifier::detached),
            child_indices: node.child_indices.copy(),
          }),
          child_indices: relation.child_indices.copy(),
        }),
      )
  }
}

///|
fn EquiJoinLookupSpec::detached(
  self : EquiJoinLookupSpec,
) -> EquiJoinLookupSpec {
  {
    ..self,
    join_pairs: self.join_pairs.copy(),
    fields: self.fields.copy(),
    filter: self.filter.detached(),
    order_by: self.order_by.map(OrderBy::detached),
  }
}
